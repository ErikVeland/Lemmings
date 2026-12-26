import CoreGraphics
import Foundation
import LemmingsAppCore
import NxlvKit
import LemmingsMobileCore

public struct GameButtonProgress: Equatable, Sendable {
    public let fraction: Double
    public let title: String
    public let value: String

    public init(_ fraction: Double, label: String) {
        self.fraction = min(1, max(0, fraction))
        value = "\(Int(self.fraction * 100))%"
        title = "\(label) \(value)"
    }

    public init(_ phase: GameAssetPack.Progress) {
        fraction = phase.fraction
        title = phase.title
        value = phase.title
    }
}

/// Shared bitmap pages. UIKit supplies input over these exact drawing rectangles.
public struct GameFrontEnd {
    /// A 280-point pane still fits at 150 percent.
    static let minimumLogicalWidth: CGFloat = 180

    private static let macPlayCaptionInset: CGFloat = 6

    public enum GameLogo: String, Equatable, Sendable { case lemmings2, lemmings3 }
    public struct TextRun: Equatable, Sendable {
        @GameDisplayText public var text: String
        public var palette: GameMenuTypography.Palette
        public init(_ text: String, _ palette: GameMenuTypography.Palette) { self.text = text; self.palette = palette }
    }
    public struct Action: Equatable, Sendable {
        public enum Icon: Equatable, Sendable { case favourite, spotlight, coffee(earned: Bool), postcard }
        public enum Group: Int, CaseIterable, Sendable { case level, playback, inspection, preferences }
        /// Related tools share a section across pause and replay pages.
        public var group: Group = .level
        /// List tools with different row values occupy separate toolbar rows.
        public var listToolRow: Int = 0
        public var id: String
        @GameDisplayText public var title: String
        public var enabled: Bool
        public var primary: Bool
        public var selected: Bool
        public var toggleValue: Bool?
        public var busy = false
        public var downloadProgress: GameButtonProgress?
        public var portrait: Int?
        public var backNavigation: Bool?
        public var gameLogo: GameLogo?
        public var icon: Icon?
        public var titleRuns: [TextRun] = []
        fileprivate var captionText: String { titleRuns.isEmpty ? title : titleRuns.map(\.text).joined() }
        fileprivate func stackingMacPlayProgress() -> Action {
            guard titleRuns.count == 2 else { return self }
            var action = self
            let progress = titleRuns[1].text.trimmingCharacters(in: .whitespaces)
            action.titleRuns[1].text = "\n" + progress
            return action
        }
        var visibleTitle: String { icon == nil ? title : "" }
        public var isBackNavigation: Bool {
            if let backNavigation { return backNavigation }
            if ["back", "cancel", "library", "close", "home"].contains(id) { return true }
            let label = title.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            return [L10n.text("Back"), L10n.text("BACK"), L10n.text("Cancel"), L10n.text("CANCEL"), L10n.text("Library"), L10n.text("LIBRARY"), L10n.text("Close"), L10n.text("CLOSE")].map { $0.uppercased() }.contains(label) || label.hasPrefix(L10n.text("Back ").uppercased())
        }
        public init(_ id: String, _ title: String, enabled: Bool = true,
                    primary: Bool = false, selected: Bool = false, portrait: Int? = nil, backNavigation: Bool? = nil,
                    gameLogo: GameLogo? = nil, icon: Icon? = nil, listToolRow: Int = 0) {
            self.id = id; self.title = title; self.enabled = enabled
            self.primary = primary; self.selected = selected
            self.portrait = portrait
            self.backNavigation = backNavigation
            self.gameLogo = gameLogo
            self.icon = icon
            self.listToolRow = listToolRow
        }
    }
    public struct Page: Equatable, Sendable {
        @GameDisplayText public var title: String
        @GameDisplayText public var subtitle: String
        var subtitleSizingText: String?
        public var home: Bool
        /// Play's game list: Home's route and game grid under a plain page title.
        public var gameLibrary = false
        public var macTitleMenu = false
        public var macPlayCaptionScale: CGFloat = 1
        var actionTextScale: CGFloat = 1
        var increasedContrast = false
        public var homeInitials: String
        public var homeNextPlayerIndex: Int? = nil
        public var homeNextPlayerName: String? {
            guard let homeNextPlayerIndex else { return nil }
            let names = homeInitials.replacingOccurrences(of: " vs ", with: " v ", options: .caseInsensitive)
                .components(separatedBy: " v ")
            return names.indices.contains(homeNextPlayerIndex) ? names[homeNextPlayerIndex] : nil
        }
        public var subtitleRuns: [TextRun] = []
        public var titleRuns: [TextRun] = []
        public var rows: [Action]
        /**
         * Settings use fixed tabs and bottom navigation in horizontal layouts.
         */
        public var settingsTabs: [Action]? = nil
        public var settingsIndex = false
        /// Search and list-wide actions belong to a separate, fixed toolbar.
        public var listTools: [Action] = []
        public var details: [String]
        public var footer: [Action]
        /// Hardware Back can choose a safe, visible action on a required-choice page.
        public var backActionID: String?
        /// A required choice can retain its primary styling while focusing a safer action.
        public var preferredInitialActionID: String?
        public var backAction: Action? {
            let actions = rows + footer
            if let backActionID { return actions.first { $0.id == backActionID && $0.enabled } }
            return footer.last { $0.enabled && $0.isBackNavigation }
        }
        public var detailHeadings: Set<Int> = []
        public var detailTitles: Set<Int> = []
        /// Paragraph pages set body details flush left in their authored case.
        public var reading = false
        /// Reading lists, such as control help, keep their items close together.
        public var listDetails = false
        /// Space after each detail. Reading paragraphs take a blank-line gap.
        public var detailGap: CGFloat { reading && !listDetails ? 18 : 6 }
        public func readsDetail(_ index: Int) -> Bool {
            reading && !detailHeadings.contains(index) && !detailTitles.contains(index)
        }
        /// Forward actions finish the footer, including when the grid wraps.
        /// A confirmation's safe default stays in its leading position.
        public var orderedFooter: [Action] {
            func forward(_ action: Action) -> Bool {
                action.primary && !action.isBackNavigation
            }
            return footer.filter(\.isBackNavigation)
                + footer.filter { !$0.isBackNavigation && !forward($0) } + footer.filter(forward)
        }
        public var preview: Bool
        /// Codes and other complete images fit inside the pane; level scenery fills it.
        public var previewFitsImage = false
        public var previewAction: Action? {
            guard preview, !previewFitsImage else { return nil }
            let actions = rows + orderedFooter
            return actions.first { $0.id == "play" }
                ?? actions.first { $0.primary && !$0.isBackNavigation }
        }
        public var pause: MobilePauseSummary? = nil
        public var televisionGrid = false
        public var result = false
        public var resultProgress: MobileResultProgress?
        public var achievementItems: [MobileResultAchievementsArt.Item]?
        /// Earned rescue stars, 0 to 3, drawn as filled or outlined stars below the subtitle.
        public var stars: Int?
        public var footerColumns: Int?
        /// Short peer lists can also use the adaptive columns applied to longer lists.
        public var pairsRows = false
        /// Keep ordered steps or another deliberately linear list in one column.
        public var singleColumnRows = false
        public var rowHeadings: [String: String] = [:]
        public var rowGroupStarts: Set<String> = []
        public init(title: String, subtitle: String = "", home: Bool = false,
                    rows: [Action] = [], details: [String] = [], footer: [Action] = [], preview: Bool = false,
                    footerColumns: Int? = nil, homeInitials: String = "") {
            self.title = title; self.subtitle = subtitle; self.home = home
            self.rows = rows; self.details = details; self.footer = footer; self.preview = preview
            self.footerColumns = footerColumns
            self.homeInitials = homeInitials
        }
    }
    public static func levelLoading(_ title: String) -> Page {
        Page(title: L10n.text("Loading..."), subtitle: title,
             footer: [.init("back", L10n.text("Back"))])
    }

    public struct Target: Equatable {
        public let action: Action
        public let frame: CGRect
    }
    public struct Layout {
        public let size: CGSize
        public let board: CGRect
        public let heading: CGRect
        public let subtitle: CGRect
        public let preview: CGRect
        public let details: [CGRect]
        public let targets: [Target]
        public var resultProgress: CGRect = .zero
        public var initials: CGRect = .zero
        public var stars: CGRect = .zero
        public var secondaryBoard: CGRect? = nil
        public var libraryHeading: CGRect? = nil
        public var rowHeadings: [(String, CGRect)] = []
        var compactActionPanel = false
        public func action(at point: CGPoint) -> String? {
            // The pinned footer draws over the scrolling rows.
            targets.last { $0.action.enabled && $0.frame.contains(point) }?.action.id
        }
    }

    /// Keeps drawing and input frames together around display obstructions.
    public static func avoidingObstructions(_ layout: Layout, obstacles: [CGRect]) -> Layout {
        guard !obstacles.isEmpty else { return layout }
        let bounds = CGRect(origin: .zero, size: layout.size)
        var placed: [Target] = []
        for (index, target) in layout.targets.enumerated() {
            let frame = target.frame
            guard obstacles.contains(where: { $0.intersects(frame) }) else {
                placed.append(target)
                continue
            }
            let occupied = placed.map(\.frame) + layout.targets.dropFirst(index + 1).map(\.frame)
            var candidates = [frame]
            for obstacle in obstacles where obstacle.intersects(frame) {
                candidates += [frame.offsetBy(dx: obstacle.minX - frame.maxX - 4, dy: 0),
                               frame.offsetBy(dx: obstacle.maxX - frame.minX + 4, dy: 0),
                               frame.offsetBy(dx: 0, dy: obstacle.minY - frame.maxY - 4),
                               frame.offsetBy(dx: 0, dy: obstacle.maxY - frame.minY + 4)]
                let leftWidth = obstacle.minX - frame.minX - 4
                let rightX = obstacle.maxX + 4
                let minimumWidth = max(44, (target.action.visibleTitle.split(whereSeparator: \.isWhitespace)
                    .map { GameTextLayout.width(of: String($0)) }.max() ?? 0) + 32)
                func captionHeight(_ width: CGFloat) -> CGFloat {
                    max(frame.height, GameTextLayout.height(target.action.visibleTitle, width: width - 32) + 8)
                }
                if leftWidth >= minimumWidth {
                    candidates.append(CGRect(x: frame.minX, y: frame.minY, width: leftWidth, height: captionHeight(leftWidth)))
                }
                if frame.maxX - rightX >= minimumWidth {
                    candidates.append(CGRect(x: rightX, y: frame.minY, width: frame.maxX - rightX, height: captionHeight(frame.maxX - rightX)))
                }
            }
            let suitable = candidates.filter { candidate in
                bounds.contains(candidate) && !obstacles.contains(where: { $0.intersects(candidate) })
                    && !occupied.contains(where: { $0.intersects(candidate) })
                    && !candidate.intersects(layout.heading)
            }
            let nearest = suitable.min { a, b in
                abs(a.midX - frame.midX) + abs(a.midY - frame.midY)
                    < abs(b.midX - frame.midX) + abs(b.midY - frame.midY)
            } ?? frame
            placed.append(Target(action: target.action, frame: nearest))
        }
        for blocked in placed where obstacles.contains(where: { $0.intersects(blocked.frame) }) {
            let indices = placed.indices.filter {
                abs(placed[$0].frame.minY - blocked.frame.minY) < 0.01 &&
                abs(placed[$0].frame.height - blocked.frame.height) < 0.01
            }.sorted { placed[$0].frame.minX < placed[$1].frame.minX }
            guard indices.count > 1, let first = indices.first, let last = indices.last else { continue }
            let row = CGRect(x: placed[first].frame.minX, y: blocked.frame.minY,
                             width: placed[last].frame.maxX - placed[first].frame.minX, height: blocked.frame.height)
            let regions = obstacles.map { MobileReservedRegion(kind: .occlusion,
                frame: MobileRect(x: $0.minX, y: $0.minY, width: $0.width, height: $0.height)) }
            let clear = MobileDisplayRegions.clearHorizontalFrame(
                MobileRect(x: row.minX, y: row.minY, width: row.width, height: row.height), avoiding: regions)
            let gap: CGFloat = 8
            let width = (clear.width - CGFloat(indices.count - 1) * gap) / CGFloat(indices.count)
            guard width >= 44, indices.allSatisfy({
                GameTextLayout.height(placed[$0].action.visibleTitle, width: width - 32) + 8 <= row.height
            }) else { continue }
            for (column, index) in indices.enumerated() {
                placed[index] = Target(action: placed[index].action,
                    frame: CGRect(x: clear.x + CGFloat(column) * (width + gap), y: row.minY, width: width, height: row.height))
            }
        }
        var result = Layout(size: layout.size, board: layout.board, heading: layout.heading,
            subtitle: layout.subtitle, preview: layout.preview, details: layout.details, targets: placed)
        result.resultProgress = layout.resultProgress
        result.initials = layout.initials
        result.stars = layout.stars
        result.secondaryBoard = layout.secondaryBoard
        result.libraryHeading = layout.libraryHeading
        result.compactActionPanel = layout.compactActionPanel
        let regions = obstacles.map { MobileReservedRegion(kind: .occlusion,
            frame: MobileRect(x: $0.minX, y: $0.minY, width: $0.width, height: $0.height)) }
        result.rowHeadings = layout.rowHeadings.map { title, frame in
            guard obstacles.contains(where: { $0.intersects(frame) }) else { return (title, frame) }
            let shifts = obstacles.filter { $0.intersects(frame) }.flatMap { obstacle in
                [frame.offsetBy(dx: obstacle.maxX - frame.minX + 2, dy: 0),
                 frame.offsetBy(dx: obstacle.minX - frame.maxX - 2, dy: 0)]
            }
            if let shifted = shifts.first(where: { candidate in
                bounds.contains(candidate) && !obstacles.contains(where: { $0.intersects(candidate) })
            }) { return (title, shifted) }
            let clear = MobileDisplayRegions.clearHorizontalFrame(
                MobileRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height), avoiding: regions)
            guard clear.width > 0, GameTextLayout.height(title, width: clear.width) <= frame.height else { return (title, frame) }
            return (title, CGRect(x: clear.x, y: clear.y, width: clear.width, height: clear.height))
        }
        return result
    }

    public static func layout(_ page: Page, width: CGFloat, minimumHeight: CGFloat, boxedHome: Bool = false,
                              bookHomePanes: [CGRect] = [], fillsResultPane: Bool = false,
                              macPlayFont: ClassicMacUserInterface.Font? = nil) -> Layout {
        if page.televisionGrid { return TVMenuPresentation.settingsLayout(page, width: width, height: minimumHeight) }
        if page.pause != nil { return MobilePauseArt.layout(page, width: width, minimumHeight: minimumHeight) }
        if page.achievementItems != nil { return MobileResultAchievementsArt.layout(page, width: width, minimumHeight: minimumHeight) }
        if page.result { return resultLayout(page, width: width, minimumHeight: minimumHeight, fillsPane: fillsResultPane) }
        if page.gameLibrary { return homeLayout(page, width: width, minimumHeight: minimumHeight, macPlayFont: macPlayFont) }
        if page.home {
            if bookHomePanes.count == 2 {
                return MobileBookHomeArt.layout(page, width: width, height: minimumHeight, panes: bookHomePanes)
            }
            if boxedHome { return boxedHomeLayout(page, width: width, minimumHeight: minimumHeight) }
            return homeLayout(page, width: width, minimumHeight: minimumHeight)
        }
        let width = max(minimumLogicalWidth, width)
        let inset: CGFloat = width < 280 ? 6 : width < 600 ? 14 : 32
        let settings = page.settingsTabs != nil
        let boardWidth = min(settings ? 760 : 1032, width - inset * 2)
        let x = (width - boardWidth) / 2
        let padding: CGFloat = width < 280 ? 10 : 20
        let inner = boardWidth - padding * 2
        let left = x + padding
        let requestedColumns = page.footerColumns ?? (boardWidth >= 620 ? 3 : 2)
        let minimumCaptionWidth = page.footer.map { action in
            action.icon != nil ? 44 : (action.title.split(whereSeparator: \.isWhitespace).map {
                GameTextLayout.width(of: String($0))
            }.max() ?? 0) * page.actionTextScale + (action.primary ? 48 : 24)
        }.max() ?? 44
        let fittingColumns = max(1, Int((inner + 12) / (minimumCaptionWidth + 12)))
        let footerGrid = GameFooterGrid(actions: page.orderedFooter,
            columns: min(requestedColumns, fittingColumns), spanSingleAction: true)
        // A short, wide screen puts the preview beside its details so the actions stay in view.
        let compact = page.preview && width >= 280 && minimumHeight < 520 && width > minimumHeight * 1.3
        let textOnly = !page.preview && page.rows.isEmpty
        let compactActions = !page.preview && !page.reading && page.details.isEmpty
            && page.stars == nil && page.listTools.isEmpty && !(page.rows.isEmpty && page.footer.isEmpty)
        let titleScale = (textOnly && width >= 280) || boardWidth >= 620 || page.actionTextScale >= 1.5 ? 2 : 1
        let headingHeight = max(compact ? 40 : 52, GameTextLayout.height(page.title, width: inner, face: .large, scale: titleScale))
        let heading = CGRect(x: left, y: compact ? 28 : 32, width: inner, height: headingHeight)
        let subtitleWidth = inner
        let subtitleHeight = GameTextLayout.height(page.subtitle, width: subtitleWidth)
        let reservedHeight = page.subtitleSizingText.map { GameTextLayout.height($0, width: subtitleWidth) } ?? 0
        let subtitle = CGRect(x: left, y: heading.maxY + (compact ? 2 : 8), width: subtitleWidth,
            height: max(subtitleHeight, reservedHeight))
        var y = subtitle.maxY + (compact ? 8 : 16)
        var stars = CGRect.zero
        if page.stars != nil {
            stars = CGRect(x: x + (boardWidth - 123) / 2, y: y - 4, width: 123, height: 27)
            y = stars.maxY + 12
        }
        var targets: [Target] = []
        let grid = GameListGrid(actions: page.rows, width: inner,
            columnsEnabled: !page.singleColumnRows && (page.pairsRows || page.rows.count >= 2),
            minimumColumnWidth: page.settingsIndex ? 164 : 260 * page.actionTextScale,
            minimumHeight: page.settingsIndex ? 44 : 52,
            captionInset: page.settingsIndex ? 24 : 48, rowHeadings: page.rowHeadings,
            groupStarts: page.rowGroupStarts, alignColumns: page.settingsIndex, textScale: page.actionTextScale)
        targets += grid.targets.map { Target(action: $0.action, frame: $0.frame.offsetBy(dx: left, dy: y)) }
        let rowHeadings = grid.headings.map { ($0.0, $0.1.offsetBy(dx: left, dy: y)) }
        if !page.rows.isEmpty { y += grid.height + 8 }
        var preview = CGRect.zero
        var details: [CGRect] = []
        let readingWidth = page.reading ? min(720, inner) : inner
        let readingX = x + (boardWidth - readingWidth) / 2
        if compact {
            let footerRows = footerGrid.rows
            let room = max(80, minimumHeight - y - CGFloat(footerRows) * 60 - 36 - 12)
            let previewWidth = min(inner * 0.55, room * 2)
            preview = CGRect(x: left, y: y, width: previewWidth, height: previewWidth / 2)
            let side = inner - previewWidth - 16
            var detailY = y
            for (index, value) in page.details.enumerated() {
                let height = GameTextLayout.height(value, width: side, face: page.detailTitles.contains(index) ? .large : .small)
                if page.detailHeadings.contains(index) || page.detailTitles.contains(index) { detailY += 8 }
                details.append(CGRect(x: preview.maxX + 16, y: detailY, width: side, height: height))
                detailY += height + (page.readsDetail(index) ? 24 : 6)
            }
            y = max(preview.maxY, detailY) + 12
        } else {
            if page.preview {
                let previewWidth = inner
                let detailHeight = page.details.enumerated().reduce(CGFloat.zero) { total, entry in
                    total + GameTextLayout.height(entry.element, width: previewWidth,
                        face: page.detailTitles.contains(entry.offset) ? .large : .small) + page.detailGap
                        + (page.detailHeadings.contains(entry.offset) || page.detailTitles.contains(entry.offset) ? 12 : 0)
                }
                let footerCell = (inner - CGFloat(footerGrid.columns - 1) * 12) / CGFloat(footerGrid.columns)
                let actionHeight = max(48, page.footer.map {
                    GameTextLayout.height($0.visibleTitle, width: footerCell - ($0.primary ? 48 : 24)) + 8
                }.max() ?? 48)
                let room = minimumHeight - y - 16 - detailHeight - CGFloat(footerGrid.rows) * (actionHeight + 12) - 36
                preview = CGRect(x: left, y: y, width: previewWidth,
                                 height: min(360, previewWidth / 2, max(80, room)))
                y = preview.maxY + 16
            }
            for (index, value) in page.details.enumerated() {
                let height = GameTextLayout.height(value, width: readingWidth, face: page.detailTitles.contains(index) ? .large : .small)
                if page.detailHeadings.contains(index) || page.detailTitles.contains(index) { y += 12 }
                details.append(CGRect(x: readingX, y: y, width: readingWidth, height: height))
                y += height + (page.readsDetail(index) ? 24 : 6)
            }
        }
        let columns = footerGrid.columns
        let rows = footerGrid.rows
        let loneSettingsBack = settings && page.footer.count == 1 && page.footer[0].isBackNavigation
        let footerWidth = loneSettingsBack ? min(220, inner) : inner
        let cell = (footerWidth - CGFloat(columns - 1) * 12) / CGFloat(columns)
        let footerHeight = max(48, page.footer.map {
            ceil(GameTextLayout.height($0.visibleTitle, width: (cell - ($0.primary ? 48 : 24)) / page.actionTextScale)
                 * page.actionTextScale) + 8
        }.max() ?? 48)
        let footerPitch = footerHeight + 12
        let footerSpace = CGFloat(rows) * footerPitch
        let contentHeight = y + (compactActions && rows == 0 ? 16 : footerSpace + 36)
        let height = max(minimumHeight, contentHeight)
        let offset = compactActions ? max(0, floor((height - contentHeight) / 2)) : 0
        y = compactActions ? y + 12 : max(y + 12, height - footerSpace - 24)
        let textOnlyBottom = details.last?.maxY ?? subtitle.maxY
        let textOnlyOffset = textOnly && !compactActions
            ? max(0, floor((y - 12 + 24 - heading.minY - textOnlyBottom) / 2))
            : 0
        for slot in footerGrid.slots {
            targets.append(Target(action: slot.action, frame: footerGrid.frame(for: slot, x: left, y: y, width: footerWidth,
                height: footerHeight, gap: 12, rowGap: 12)))
        }
        var layout = Layout(size: CGSize(width: width, height: height),
                      board: CGRect(x: x, y: 16 + offset, width: boardWidth,
                                    height: (compactActions ? contentHeight : height) - 32),
                      heading: heading.offsetBy(dx: 0, dy: textOnlyOffset + offset),
                      subtitle: subtitle.offsetBy(dx: 0, dy: textOnlyOffset + offset), preview: preview,
                      details: details.map { $0.offsetBy(dx: 0, dy: textOnlyOffset) },
                      targets: targets.map { Target(action: $0.action, frame: $0.frame.offsetBy(dx: 0, dy: offset)) })
        layout.stars = stars
        layout.compactActionPanel = compactActions
        layout.rowHeadings = rowHeadings.map { ($0.0, $0.1.offsetBy(dx: 0, dy: offset)) }
        return layout
    }

    private static func boxedHomeLayout(_ page: Page, width: CGFloat, minimumHeight: CGFloat) -> Layout {
        let content = homeLayout(page, width: min(1100, width),
            minimumHeight: max(0, minimumHeight - 48), compact: true)
        let offset = CGPoint(x: floor((width - content.size.width) / 2),
            y: max(0, floor((minimumHeight - content.size.height) / 2)))
        func move(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: offset.x, dy: offset.y) }
        return Layout(size: CGSize(width: width, height: max(minimumHeight, content.size.height)),
            board: move(content.board), heading: move(content.heading), subtitle: move(content.subtitle),
            preview: .zero, details: [], targets: content.targets.map { Target(action: $0.action, frame: move($0.frame)) },
            initials: move(content.initials))
    }

    static func homeAboutWidth(_ action: Action, available: CGFloat) -> CGFloat {
        min(max(62, floor(available * 0.30)), max(62, GameTextLayout.width(of: action.visibleTitle) + 24))
    }

    private static func homeLayout(_ page: Page, width: CGFloat, minimumHeight: CGFloat, compact: Bool = false,
                                   macPlayFont: ClassicMacUserInterface.Font? = nil) -> Layout {
        let width = max(minimumLogicalWidth, width)
        let boardWidth = min(1100, width - 24), x = (width - boardWidth) / 2
        let inner = boardWidth - 24
        let mac = page.macTitleMenu
        let portraitPhone = !mac && (width < 280 || width < 600 && width < minimumHeight)
        let columns = portraitPhone ? 1 : 2
        let gap: CGFloat = portraitPhone || compact || mac ? 8 : 12
        let groupGap: CGFloat = compact || mac ? 12 : 24
        let about = page.home && !mac && !page.footer.contains(where: { $0.id == "whatsNew" })
            ? page.footer.first(where: { $0.id == "about" }) : nil
        let aboutWidth = about.map { homeAboutWidth($0, available: inner) } ?? 0
        var headerIDs: Set<String> = ["settings", "whatsNew"]
        if about != nil { headerIDs.insert("about") }
        let footer = page.orderedFooter.filter { !headerIDs.contains($0.id) }
        let requestedFooterColumns = portraitPhone ? 1 : mac ? 2 : 3
        let minimumCaptionWidth = footer.map { action in
            if action.icon != nil { return 44 }
            let words = mac ? [action.title] : action.title.split(whereSeparator: \.isWhitespace).map(String.init)
            return (words.map { GameTextLayout.width(of: $0) }.max() ?? 0) + (action.primary ? 48 : 24)
        }.max() ?? 44
        let fittingFooterColumns = max(1, Int((inner + gap) / (minimumCaptionWidth + gap)))
        let footerGrid = GameFooterGrid(actions: footer, columns: min(requestedFooterColumns, fittingFooterColumns),
            spanSingleAction: true, alignTrailing: false)
        let footerCell = (inner - CGFloat(footerGrid.columns - 1) * gap) / CGFloat(footerGrid.columns)
        // A short status such as Loading... sits in a fixed header slot beside Settings,
        // so it never moves the logo or the actions when it appears.
        let loading = L10n.text("Loading...")
        let statusSlot = mac && page.subtitle.isEmpty ? 0 : GameTextLayout.width(of: loading) + 8
        let statusWidth = GameTextLayout.width(of: page.subtitle)
        let headerY: CGFloat = mac ? 14 : 22
        let headerHeight: CGFloat = mac && page.gameLibrary ? 36 : 44
        let hasTools = page.footer.contains { headerIDs.contains($0.id) }
        let stackTools = width < 280 && hasTools && !mac
        let edgeInset: CGFloat = hasTools && !stackTools ? (mac ? 50 : 62) : 12
        let titleWidth = page.home ? min(180, inner / 2) : GameTextLayout.width(of: page.title, face: .large)
        let canShareHeader = !stackTools && boardWidth >= 2 * (edgeInset + statusSlot) + titleWidth
        let headerStatus = canShareHeader && !page.subtitle.contains("\n") && statusWidth <= statusSlot
        let headerInset = edgeInset + (headerStatus ? statusSlot : 0)
        let leadingHeaderInset = max(headerInset, aboutWidth == 0 || stackTools ? 0 : aboutWidth + 20)
        let headingWidth = boardWidth - leadingHeaderInset - headerInset
        let heading = CGRect(x: x + leadingHeaderInset, y: headerY + (stackTools ? headerHeight + 4 : 0),
            width: headingWidth, height: width < 280 && !page.home
                ? max(headerHeight, GameTextLayout.height(page.title, width: headingWidth, face: .large)) : headerHeight)
        let headerBottom = heading.maxY + 4
        let statusHeight = GameTextLayout.height(!canShareHeader && page.subtitle.isEmpty ? loading : page.subtitle, width: inner)
        let subtitle = headerStatus
            ? CGRect(x: x + boardWidth - edgeInset - statusWidth, y: headerY + floor((headerHeight - statusHeight) / 2),
                     width: statusWidth, height: statusHeight)
            : CGRect(x: x + 12, y: headerBottom, width: inner, height: statusHeight)
        let headerEnd = headerStatus ? headerBottom : subtitle.maxY
        let showsTurnAtTop = page.homeNextPlayerIndex != nil
        let turnInitials = CGRect(x: x + 12, y: headerEnd + (mac ? 2 : 4), width: inner,
            height: showsTurnAtTop ? (mac ? 20 : 22) : 0)
        let gameStart = page.rows.firstIndex {
            $0.id.hasPrefix("family.") || ["classic", "neolemmix", "l2", "l3"].contains($0.id)
        } ?? page.rows.count
        let library = Array(page.rows.dropFirst(gameStart))
        let routes = Array(page.rows.prefix(gameStart))
        let games = [library.filter { $0.gameLogo == nil }, library.filter { $0.gameLogo != nil }]
        let primary = Array(routes.prefix(1))
        let otherRoutes = Array(routes.dropFirst())
        let sections = (mac && page.gameLibrary ? [primary] + games + [otherRoutes]
            : mac ? [primary, otherRoutes] + games : [routes] + games).filter { !$0.isEmpty }
        var targets: [Target] = []
        var gamesHeading: CGRect?
        var y = (showsTurnAtTop ? turnInitials.maxY : headerEnd) + (mac ? 8 : 16)
        for (section, actions) in sections.enumerated() {
            let gameSection = mac && page.gameLibrary && actions[0].id.hasPrefix("family.")
            if section > 0 { y += gameSection && gamesHeading != nil ? gap : groupGap }
            if gameSection, gamesHeading == nil {
                let height = GameTextLayout.height(L10n.text("Games"), width: inner)
                gamesHeading = CGRect(x: x + 12, y: y, width: inner, height: height)
                y += height + gap
            }
            // Game logos pair up side by side even in one-column portrait, so each logo stays large.
            let logos = actions.allSatisfy { $0.gameLogo != nil }
            let compactGames = gameSection && !logos
            let captionScale = page.macPlayCaptionScale
            let widestGameCaption = compactGames ? actions.map {
                GameTextLayout.width(of: $0.captionText, font: macPlayFont) * captionScale
            }.max() ?? 0 : 0
            let threeColumnWidth = (inner - 2 * gap) / 3
            let useThreeColumns = (compactGames && widestGameCaption <= threeColumnWidth - 2 * macPlayCaptionInset)
                || (compact && section > 0 && !logos && width >= 800)
                || (actions.count == 3 && section == 0 && gameStart > 0 && width >= 600)
            let fullWidthRoutes = mac && page.gameLibrary && !gameSection
            let sectionColumns = fullWidthRoutes || width < 280 ? 1 : useThreeColumns ? 3 : logos ? 2 : columns
            let cell = (inner - CGFloat(sectionColumns - 1) * gap) / CGFloat(sectionColumns)
            let stackProgress = compactGames
                && widestGameCaption > (actions.count == 1 ? inner : cell) - 2 * macPlayCaptionInset
            let rowHeight = logos ? CGFloat(mac || compact ? 64 : 112)
                : compactGames ? 44 * captionScale
                : mac ? (actions.contains(where: \.primary) ? 52 : 40) : max(44, actions.map {
                GameTextLayout.height($0.visibleTitle, width: (actions.count == 1 ? inner : cell) - 48) + 8
            }.max() ?? 44)
            for start in stride(from: 0, to: actions.count, by: sectionColumns) {
                let group = actions[start..<min(start + sectionColumns, actions.count)].map {
                    stackProgress ? $0.stackingMacPlayProgress() : $0
                }
                let rowCell = (inner - CGFloat(group.count - 1) * gap) / CGFloat(group.count)
                var height = rowHeight
                if compactGames, let macPlayFont {
                    let width = (rowCell - 2 * macPlayCaptionInset) / captionScale
                    for action in group {
                        let caption = GameMenuTypography.menuText(action.captionText)
                        let lines = GameTextLayout.lines(caption, width: width, font: macPlayFont)
                        let heightOfText = CGFloat(lines.count * macPlayFont.height(of: caption))
                        height = max(height, ceil(heightOfText * captionScale) + 4)
                    }
                }
                for (column, action) in group.enumerated() {
                    let frame = CGRect(x: x + 12 + CGFloat(column) * (rowCell + gap), y: y,
                        width: rowCell, height: height)
                    targets.append(Target(action: action, frame: frame))
                }
                y += height + gap
            }
            y -= gap
        }
        y += mac && page.home ? 8 : groupGap
        let initials = showsTurnAtTop ? turnInitials
            : CGRect(x: x + 12, y: y, width: inner, height: page.homeInitials.isEmpty ? 0 : 22)
        if !showsTurnAtTop { y = initials.maxY + (mac ? 0 : 8) }
        let minimumFooterHeight: CGFloat = mac ? 40 : 44
        let footerHeight = mac ? minimumFooterHeight : max(minimumFooterHeight, footer.map {
            GameTextLayout.height($0.visibleTitle, width: footerCell - 24) + 8
        }.max() ?? minimumFooterHeight)
        for slot in footerGrid.slots {
            targets.append(Target(action: slot.action, frame: footerGrid.frame(for: slot, x: x + 12, y: y, width: inner,
                height: footerHeight, gap: gap, rowGap: gap)))
        }
        let contentHeight = y + CGFloat(footerGrid.rows) * (footerHeight + gap) + (mac ? 10 : 12)
        let height = max(minimumHeight, contentHeight)
        let toolSize: CGFloat = mac ? 34 : 44
        for action in page.orderedFooter where headerIDs.contains(action.id) {
            targets.append(Target(action: action, frame: CGRect(
                x: action.id == "settings" ? x + boardWidth - 12 - toolSize : x + 12,
                y: headerY + (headerHeight - toolSize) / 2, width: action.id == "about" ? aboutWidth : toolSize,
                height: toolSize)))
        }
        let logoGrowth = page.home ? min(height - contentHeight,
            max(0, GameMenuLogo.preferredHeight(width: heading.width) - heading.height)) : 0
        let offset = floor(max(0, (height - contentHeight - logoGrowth) / 2))
        let boardTop: CGFloat = mac ? 4 : 12
        let boardBottom: CGFloat = mac ? 0 : 12
        return Layout(size: CGSize(width: width, height: height),
            board: CGRect(x: x, y: boardTop + offset, width: boardWidth,
                height: contentHeight + logoGrowth - boardTop - boardBottom),
            heading: CGRect(x: heading.minX, y: heading.minY + offset,
                width: heading.width, height: heading.height + logoGrowth),
            subtitle: subtitle.offsetBy(dx: 0, dy: offset + (headerStatus ? 0 : logoGrowth)),
            preview: .zero, details: [], targets: targets.map {
                Target(action: $0.action, frame: $0.frame.offsetBy(dx: 0,
                    dy: offset + (headerIDs.contains($0.action.id) ? 0 : logoGrowth)))
            }, initials: initials.offsetBy(dx: 0, dy: offset + logoGrowth),
            rowHeadings: gamesHeading.map { [(L10n.text("Games"), $0.offsetBy(dx: 0, dy: offset))] } ?? [])
    }

    /// Results reserve room for actions first; the snapshot fills the remaining space.
    private static func resultLayout(_ page: Page, width: CGFloat, minimumHeight: CGFloat, fillsPane: Bool) -> Layout {
        let width = max(minimumLogicalWidth, width), inset: CGFloat = width < 280 ? 10 : 20
        let boardWidth = min(1032, width - 24), x = (width - boardWidth) / 2
        let inner = boardWidth - inset * 2, gap: CGFloat = 8
        let headingHeight = GameTextLayout.height(page.title, width: inner, face: .large)
        let heading = CGRect(x: x + inset, y: 24, width: inner, height: max(32, headingHeight))
        let subtitle = CGRect(x: x + inset, y: heading.maxY + 4, width: inner,
                              height: GameTextLayout.height(page.subtitle, width: inner))
        let defaultColumns = width < 280 ? 1 : width >= 600 ? 3 : 2
        let footerColumns = page.footerColumns.map { preferred in
            let minimumWidth = page.footer.map { action in
                GameTextLayout.width(of: action.visibleTitle) + (action.primary ? 48 : 24)
            }.max() ?? 44
            return min(preferred, max(1, Int((inner + gap) / (minimumWidth + gap))))
        } ?? defaultColumns
        let footerGrid = GameFooterGrid(actions: page.orderedFooter, columns: footerColumns, spanSingleAction: true)
        let columns = footerGrid.columns
        let cell = (inner - CGFloat(columns - 1) * gap) / CGFloat(columns)
        let footerHeight = max(44, page.footer.map { GameTextLayout.height($0.visibleTitle, width: cell - 48) + 8 }.max() ?? 44)
        let footerRows = footerGrid.rows
        let actionsHeight = CGFloat(footerRows) * (footerHeight + gap)
        let sideBySide = width >= 600
        let detailWidth = sideBySide ? (inner - gap) * 0.52 : inner
        let splitWidth = inner - detailWidth - gap
        // In a short, wide pane the summary and preview borrow one column, leaving the
        // other for the full progress panel without pushing the action rows below the hinge.
        let shortProgress = sideBySide && minimumHeight <= 560 && page.resultProgress != nil
        var y = subtitle.maxY + 8
        let contentTop = y
        var details: [CGRect] = []
        for value in page.details {
            let height = GameTextLayout.height(value, width: detailWidth)
            details.append(CGRect(x: sideBySide ? x + inset + inner - detailWidth : x + inset,
                                  y: y, width: detailWidth, height: height))
            y += height + page.detailGap
        }
        var progress = CGRect.zero
        if let panel = page.resultProgress {
            let progressWidth = shortProgress ? splitWidth : detailWidth
            progress = CGRect(x: sideBySide && !shortProgress ? x + inset + inner - detailWidth : x + inset,
                              y: shortProgress ? contentTop : y + 4, width: progressWidth,
                              height: panel.height(width: progressWidth))
            if !shortProgress { y = progress.maxY + gap }
        }
        var targets: [Target] = []
        for action in page.rows {
            let height = max(44, GameTextLayout.height(action.visibleTitle, width: detailWidth - 24) + 8)
            targets.append(Target(action: action, frame: CGRect(x: sideBySide ? x + inset + inner - detailWidth : x + inset,
                                                               y: y, width: detailWidth, height: height)))
            y += height + gap
        }
        let available = minimumHeight - contentTop - actionsHeight - 36
        let previewWidth = shortProgress ? detailWidth : sideBySide ? splitWidth : inner
        let previewHeight = shortProgress
            ? max(48, min(140, max(progress.maxY, minimumHeight - actionsHeight - 44) - y))
            : sideBySide ? max(64, min(220, available))
            : max(48, min(140, minimumHeight - y - actionsHeight - 36))
        let preview = CGRect(x: x + inset + (shortProgress ? splitWidth + gap : 0),
                             y: sideBySide && !shortProgress ? contentTop : y,
                             width: previewWidth, height: previewHeight)
        y = max(y, preview.maxY, progress.maxY) + 8
        let contentHeight = y + actionsHeight + 24
        let height = max(minimumHeight, contentHeight)
        let offset = fillsPane ? 0 : max(0, (height - contentHeight) / 2)
        let footerY = fillsPane ? max(y + 12, height - actionsHeight - 24) : y
        let contentBottom = max(y, preview.maxY)
        let contentOffset = fillsPane
            ? max(0, floor((24 + footerY - 12 - heading.minY - contentBottom) / 2))
            : 0
        targets = targets.map { Target(action: $0.action, frame: $0.frame.offsetBy(dx: 0, dy: contentOffset)) }
        for slot in footerGrid.slots {
            targets.append(Target(action: slot.action, frame: footerGrid.frame(for: slot, x: x + inset, y: footerY, width: inner,
                height: footerHeight, gap: gap, rowGap: gap)))
        }
        var layout = Layout(size: CGSize(width: width, height: height),
                      board: CGRect(x: x, y: 12 + offset, width: boardWidth,
                                    height: (fillsPane ? height : contentHeight) - 24),
                      heading: heading.offsetBy(dx: 0, dy: offset + contentOffset),
                      subtitle: subtitle.offsetBy(dx: 0, dy: offset + contentOffset),
                      preview: preview.offsetBy(dx: 0, dy: offset + contentOffset), details: details.map {
                          $0.offsetBy(dx: 0, dy: offset + contentOffset)
                      },
                      targets: targets.map { Target(action: $0.action, frame: $0.frame.offsetBy(dx: 0, dy: offset)) })
        if !progress.isEmpty { layout.resultProgress = progress.offsetBy(dx: 0, dy: offset + contentOffset) }
        return layout
    }

    public static func draw(_ page: Page, layout: Layout, typography: GameMenuTypography,
                            preview: CGImage? = nil, previewSource: CGRect? = nil,
                            highlighted: String? = nil, portraits: GamePortraitArt? = nil, fillsCanvas: Bool = true,
                            shape: GameControlShape = .square, drawsBackdrop: Bool = true, fullButtonFocus: Bool = false,
                            previewFocused: Bool = false, reduceFlashes: Bool = false, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        let boards = [layout.board] + (layout.secondaryBoard.map { [$0] } ?? [])
        if drawsBackdrop && fillsCanvas { context.fill(CGRect(origin: .zero, size: layout.size)) }
        // Spanned home controls float on the moving scenery, with no panel behind them.
        let floating = page.home && layout.secondaryBoard != nil && !fillsCanvas
        for board in boards where drawsBackdrop && !floating {
            if !fillsCanvas { shape.fill(board, in: context) }
            if layout.compactActionPanel || page.settingsTabs != nil { continue }
            // A drawn frame cannot match a rounded display's hardware corner radius,
            // so the display edge frames full-screen boards and the home menu.
            if shape == .rounded && (fillsCanvas || page.home) { continue }
            GameMenuFrameArt.draw(in: context, board: board, shape: shape)
            if fullButtonFocus && !page.home { GameDisplayArt.drawTVRecess(in: context, frame: board, shape: shape) }
        }
        if let heading = layout.libraryHeading {
            GameTextLayout.draw(L10n.text("Levels"), in: heading, typography: typography, face: .large,
                               palette: .green, context: context)
        }
        if page.home, let mark = typography.menuMark {
            let image = mark.image
            let size = GameMenuLogo.logicalSize(of: image)
            let frame = GameMenuLogo.frame(canvasSize: size,
                originalWidth: mark.originalWidth,
                in: layout.heading, wholeNumberScale: false)
            GameStoneArt.drawImage(image, in: frame, context: context)
        } else if !page.titleRuns.isEmpty {
            GameSemanticText.draw(page.titleRuns, in: layout.heading, typography: typography, face: .large,
                scale: layout.heading.width >= 580 && layout.heading.height >= 52 ? 2 : 1,
                preservesWords: fullButtonFocus, context: context)
        } else if page.actionTextScale >= 1.5 {
            GameTextLayout.draw(page.title, in: layout.heading, typography: typography, face: .large,
                                scale: 2, palette: .green, context: context)
        } else {
            heading(page.title, box: layout.heading, typography: typography, preservesWords: fullButtonFocus, context: context)
        }
        if page.pause == nil {
            if !page.subtitleRuns.isEmpty {
                GameSemanticText.draw(page.subtitleRuns, in: layout.subtitle, typography: typography,
                                      preservesWords: fullButtonFocus, context: context)
            } else {
                GameTextLayout.draw(page.subtitle, in: layout.subtitle, typography: typography,
                                    preservesWords: fullButtonFocus, context: context)
            }
        }
        if page.home, !page.homeInitials.isEmpty {
            GameSemanticText.draw(GameSemanticText.players(page.homeInitials, nextPlayerIndex: page.homeNextPlayerIndex),
                in: layout.initials, typography: typography, context: context)
        }
        if page.pause != nil {
            MobilePauseArt.draw(page, layout: layout, typography: typography, preview: preview,
                                previewSource: previewSource, shape: shape, preservesWords: fullButtonFocus,
                                television: fullButtonFocus, in: context)
        } else if page.preview {
            let image = preview.flatMap { preview in previewSource.flatMap { preview.cropping(to: $0.integral) } ?? preview }
            if page.previewFitsImage {
                GameDisplayArt.draw(in: context, frame: layout.preview, pixel: 2, shape: shape, television: fullButtonFocus)
                if let image {
                    drawImage(image, fittedIn: GameStoneArt.well(layout.preview, pixel: 2).insetBy(dx: 4, dy: 4), context: context)
                }
            } else {
                GameDisplayArt.drawPreview(in: context, frame: layout.preview, image: image, shape: shape, television: fullButtonFocus)
                if let action = page.previewAction, action.id == "play", action.enabled {
                    LevelCoverArt.drawAction(action.title, in: GameStoneArt.well(layout.preview, pixel: 2),
                        typography: typography, focused: previewFocused, television: fullButtonFocus,
                        reduceFlashes: reduceFlashes, context: context)
                }
                if previewFocused && fullButtonFocus && page.previewAction?.enabled == true {
                    GameStoneArt.drawFocus(in: context, frame: layout.preview, pixel: 1, shape: shape,
                                           reduceFlashes: reduceFlashes)
                }
            }
        }
        if let earned = page.stars, layout.stars != .zero {
            for index in 0..<3 {
                GameStarArt.draw(at: CGPoint(x: layout.stars.minX + CGFloat(index) * 45, y: layout.stars.minY),
                                 earned: index < earned, size: 3, context: context)
            }
        }
        if page.achievementItems != nil {
            MobileResultAchievementsArt.draw(page, layout: layout, typography: typography, in: context)
        } else if page.pause == nil {
            for (index, pair) in zip(page.details, layout.details).enumerated() {
                GameTextLayout.draw(pair.0, in: pair.1, typography: typography,
                    face: page.detailTitles.contains(index) ? .large : .small,
                    palette: page.detailHeadings.contains(index) || page.detailTitles.contains(index) ? .green : .blue,
                    alignment: page.readsDetail(index) ? .left : .center, preservesCase: page.readsDetail(index), context: context)
            }
        }
        if let progress = page.resultProgress, !layout.resultProgress.isEmpty {
            progress.draw(in: layout.resultProgress, typography: typography, context: context)
        }
        let footerIDs = Set(page.footer.map(\.id))
        let footerTargets = layout.targets.filter { footerIDs.contains($0.action.id) }
        let shelfTop = page.pause == nil ? nil : footerTargets.first.map { $0.frame.minY - 8 }
        if page.pause != nil, let first = footerTargets.first, let last = footerTargets.last {
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(CGRect(x: layout.board.minX + 1, y: first.frame.minY - 8,
                width: layout.board.width - 2, height: max(layout.size.height, last.frame.maxY + 24) - first.frame.minY + 8))
        }
        for (title, frame) in layout.rowHeadings where shelfTop.map({ frame.maxY <= $0 }) ?? true {
            GameTextLayout.draw(title, in: frame, typography: typography, palette: .green, alignment: .left, context: context)
        }
        let rowIDs = Set(page.rows.map(\.id))
        for target in layout.targets where !target.frame.isEmpty {
            context.saveGState()
            defer { context.restoreGState() }
            if let shelfTop, !footerIDs.contains(target.action.id) {
                guard target.frame.minY < shelfTop else { continue }
                context.clip(to: CGRect(x: 0, y: 0, width: layout.size.width, height: max(0, shelfTop)))
            }
            let action = target.action
            let chosen = action.enabled && (action.primary || action.selected)
            let focused = action.enabled && highlighted == action.id
            GameStoneArt.draw(in: context, frame: target.frame, selected: chosen, pixel: 1, shape: shape,
                              focused: focused && fullButtonFocus, television: fullButtonFocus, reduceFlashes: reduceFlashes)
            if page.increasedContrast {
                context.setStrokeColor(CGColor(gray: action.enabled ? 1 : 0.5, alpha: 1))
                context.setLineWidth(focused ? 3 : 2)
                shape.stroke(target.frame, inset: focused ? 1.5 : 1, in: context)
            }
            if let progress = action.downloadProgress {
                GameStoneArt.drawProgress(progress.fraction, in: context, frame: target.frame, pixel: 1, shape: shape)
                actionLabel(progress.title, box: target.frame.insetBy(dx: 12, dy: 4), typography: typography,
                    palette: .blue, alpha: 1, preservesWords: fullButtonFocus, context: context)
                if focused && !fullButtonFocus { drawFocus(target.frame, shape: shape, in: context) }
                continue
            }
            if page.home || page.macTitleMenu, !rowIDs.contains(action.id), ["settings", "whatsNew"].contains(action.id) {
                let glyph: PanelGlyphArt = action.id == "settings" ? .settings : action.busy ? .hourglass : .download
                let well = GameStoneArt.well(target.frame, pixel: 1)
                let scale = glyph.scale(fitting: well.size)
                if let image = glyph.cgImage(scale: scale) {
                    drawImage(image, fittedIn: well, context: context)
                }
                if focused && !fullButtonFocus { drawFocus(target.frame, shape: shape, in: context) }
                continue
            }
            if action.selected {
                context.setFillColor(CGColor(srgbRed: 0.48, green: 0.80, blue: 0.24, alpha: action.enabled ? 1 : 0.45))
                context.fill(CGRect(x: target.frame.minX + 8, y: target.frame.maxY - 6,
                                    width: target.frame.width - 16, height: 3))
            }
            if focused && !fullButtonFocus { drawFocus(target.frame, shape: shape, in: context) }
            if action.icon == .postcard, let card = SupportPostcard().image() {
                let well = GameStoneArt.well(target.frame, pixel: 1)
                drawImage(card, fittedIn: CGRect(x: well.midX - min(27, well.width / 2),
                    y: well.minY, width: min(54, well.width), height: well.height), context: context)
                continue
            }
            if case let .coffee(earned)? = action.icon {
                drawCoffeeMug(in: target.frame, earned: earned, context: context)
                continue
            }
            if action.icon == .favourite || action.icon == .spotlight {
                context.saveGState()
                context.setAlpha(action.enabled ? 1 : 0.45)
                GameStarArt.draw(in: target.frame, earned: action.icon == .spotlight || action.selected, context: context)
                context.restoreGState()
                continue
            }
            if action.primary, action.enabled {
                context.setFillColor(CGColor(srgbRed: 0.48, green: 0.80, blue: 0.24, alpha: 1))
                context.beginPath()
                context.move(to: CGPoint(x: target.frame.minX + 10, y: target.frame.midY - 5))
                context.addLine(to: CGPoint(x: target.frame.minX + 17, y: target.frame.midY))
                context.addLine(to: CGPoint(x: target.frame.minX + 10, y: target.frame.midY + 5))
                context.closePath(); context.fillPath()
            }
            if page.home || page.gameLibrary, let game = action.gameLogo, let image = typography.homeLogos.image(game) {
                context.saveGState()
                context.setAlpha(action.enabled ? 1 : 0.45)
                if image.shouldInterpolate { context.interpolationQuality = .low }
                drawImage(image, fittedIn: target.frame.insetBy(dx: 24, dy: 8),
                    resolutionScale: GameHomeLogoArt.resolutionScale(for: game), context: context)
                context.restoreGState()
                continue
            }
            if let portrait = action.portrait {
                portraits?.draw(portrait, in: CGRect(x: target.frame.minX + 12,
                    y: page.actionTextScale > 1 ? target.frame.midY - 18 : target.frame.minY + 7,
                    width: 30, height: 36), context: context)
            }
            let compactGame = page.macTitleMenu && page.gameLibrary
                && action.id.hasPrefix("family.") && action.gameLogo == nil
            let captionInset = compactGame ? macPlayCaptionInset : action.primary ? 24 : 12
            var caption = target.frame.insetBy(dx: captionInset, dy: 2)
            if action.portrait != nil { caption.origin.x += 36; caption.size.width -= 36 }
            if let checked = action.toggleValue {
                let box = CGRect(x: target.frame.minX + 12, y: target.frame.midY - 10, width: 20, height: 20)
                GameStoneArt.draw(in: context, frame: box, selected: checked, pixel: 1, television: fullButtonFocus)
                if checked {
                    GamePixelTypography.draw("X", in: box.insetBy(dx: 4, dy: 4), context: context,
                        typography: nil, maximumScale: 1, bitmapOnly: true)
                }
                caption.origin.x += 28
                caption.size.width -= 28
            }
            if compactGame {
                let scale = page.macPlayCaptionScale
                context.scaleBy(x: scale, y: scale)
                let box = caption.applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
                let runs = action.titleRuns.isEmpty ? [TextRun(action.title, chosen ? .green : .blue)] : action.titleRuns
                let text = action.captionText
                let singleLine = !text.contains("\n") && GameTextLayout.width(of: text, font: typography.font(.small)) <= box.width
                GameSemanticText.draw(runs, in: box, typography: typography, alpha: action.enabled ? 1 : 0.45,
                    singleLine: singleLine, context: context)
            } else if page.macTitleMenu {
                var runs = action.titleRuns
                if runs.isEmpty || GameTextLayout.width(of: runs.map(\.text).joined(),
                    font: typography.font(.small)) > caption.width {
                    runs = [.init(action.title, runs.first?.palette ?? (chosen ? .green : .blue))]
                }
                GameSemanticText.draw(runs, in: caption, typography: typography,
                    alpha: action.enabled ? 1 : 0.45, singleLine: true, context: context)
            } else if page.home {
                let runs = action.titleRuns.isEmpty ? [TextRun(action.title, rowIDs.contains(action.id) ? .green : .blue)] : action.titleRuns
                GameSemanticText.draw(runs, in: caption, typography: typography, alpha: action.enabled ? 1 : 0.45,
                    preservesWords: fullButtonFocus, context: context)
            } else if !action.titleRuns.isEmpty {
                GameSemanticText.draw(action.titleRuns, in: caption, typography: typography,
                    alpha: action.enabled ? 1 : 0.45, preservesWords: fullButtonFocus, context: context)
            } else if page.actionTextScale > 1 {
                let scale = page.actionTextScale
                context.translateBy(x: caption.minX, y: caption.minY)
                context.scaleBy(x: scale, y: scale)
                let box = CGRect(x: 0, y: 0, width: caption.width / scale, height: caption.height / scale)
                GameTextLayout.draw(action.title, in: box, typography: typography,
                    palette: chosen || action.portrait != nil ? .green : .blue,
                    alpha: action.enabled ? 1 : 0.45, context: context)
            } else {
                actionLabel(action.title, box: caption, typography: typography,
                    palette: chosen || action.portrait != nil ? .green : .blue, alpha: action.enabled ? 1 : 0.45,
                    preservesWords: fullButtonFocus, context: context)
            }
        }
    }

    private static func drawCoffeeMug(in frame: CGRect, earned: Bool, context: CGContext) {
        let rows = [
            "....s...s....",
            "...s...s.....",
            "....s...s....",
            ".............",
            ".oooooooooo..",
            ".offffffo..o.",
            ".offffffo..o.",
            ".offhfffooo..",
            "..offffo.....",
            "...oooo......",
            ".oooooooooo.."
        ]
        let scale = max(1, floor(min(frame.width / 17, frame.height / 15)))
        let origin = CGPoint(x: floor(frame.midX - 6.5 * scale), y: floor(frame.midY - 5.5 * scale))
        let outline = earned ? CGColor(srgbRed: 0.99, green: 0.78, blue: 0.32, alpha: 1) : CGColor(gray: 0.78, alpha: 1)
        let fill = CGColor(srgbRed: 0.67, green: 0.37, blue: 0.16, alpha: 1)
        for (y, row) in rows.enumerated() {
            for (x, pixel) in row.enumerated() {
                switch pixel {
                case "o", "s": context.setFillColor(outline)
                case "h" where earned: context.setFillColor(outline)
                case "f" where earned: context.setFillColor(fill)
                default: continue
                }
                context.fill(CGRect(x: origin.x + CGFloat(x) * scale, y: origin.y + CGFloat(y) * scale,
                                    width: scale, height: scale))
            }
        }
    }

    private static func drawFocus(_ frame: CGRect, shape: GameControlShape, in context: CGContext) {
        context.setStrokeColor(CGColor(gray: 1, alpha: 1))
        context.setLineWidth(1)
        shape.stroke(frame, inset: 2.5, in: context)
    }

    private static func actionLabel(_ text: String, box: CGRect, typography: GameMenuTypography,
                                    palette: GameMenuTypography.Palette, alpha: CGFloat, preservesWords: Bool,
                                    context: CGContext) {
        let lines = GameTextLayout.lines(text, width: box.width, font: typography.font(.small), preservesWords: preservesWords)
        let height = max(1, typography.height(of: text, face: .small, scale: 1))
        let count = min(lines.count, Int(box.height / height))
        let top = box.midY - CGFloat(count) * height / 2
        for (index, value) in lines.prefix(count).enumerated() {
            line(value, box: CGRect(x: box.minX, y: top + CGFloat(index) * height, width: box.width, height: height),
                 typography: typography, palette: palette, alpha: alpha, context: context)
        }
    }

    private static func heading(_ text: String, box: CGRect, typography: GameMenuTypography, preservesWords: Bool = false,
                                context: CGContext) {
        GameTextLayout.draw(text, in: box, typography: typography, face: .large,
                            scale: box.width >= 580 && box.height >= 52 ? 2 : 1, palette: .green,
                            preservesWords: preservesWords, context: context)
    }

    private static func wrapped(_ text: String, face: GameMenuTypography.Face, width: CGFloat,
                                typography: GameMenuTypography) -> [String] {
        GameTextLayout.lines(text, width: width, face: face, font: typography.font(face))
    }

    private static func line(_ text: String, box: CGRect, typography: GameMenuTypography,
                             face: GameMenuTypography.Face = .small, palette: GameMenuTypography.Palette = .blue,
                             alpha: CGFloat = 1, scale fixed: Int? = nil, context: CGContext) {
        let scale = fixed ?? (face == .large && typography.width(of: GameMenuTypography.menuText(text), face: face, scale: 2) <= box.width ? 2 : 1)
        let height = typography.height(of: text, face: face, scale: scale)
        typography.menuLine(text, in: CGRect(x: box.minX, y: box.midY - height / 2, width: box.width, height: height),
                            context: context, face: face, scale: scale, alpha: alpha, palette: palette)
    }
    private static func image(_ frame: ClassicMacArtwork.Frame) -> CGImage? {
        guard let provider = CGDataProvider(data: frame.rgba as CFData) else { return nil }
        return CGImage(width: frame.width, height: frame.height, bitsPerComponent: 8,
                       bitsPerPixel: 32, bytesPerRow: frame.width * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    private static func drawImage(_ image: CGImage, fittedIn box: CGRect, resolutionScale: CGFloat = 1, context: CGContext) {
        let width = CGFloat(image.width) / resolutionScale, height = CGFloat(image.height) / resolutionScale
        let fit = min(box.width / width, box.height / height)
        let factor = fit >= 1 ? floor(fit) : fit
        let size = CGSize(width: width * factor, height: height * factor)
        let frame = CGRect(x: floor(box.midX - size.width / 2), y: floor(box.midY - size.height / 2), width: size.width, height: size.height)
        GameStoneArt.drawImage(image, in: frame, context: context)
    }
}
