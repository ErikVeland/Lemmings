import CoreGraphics
import NxlvKit

/// Lists fill readable columns in reading order without crossing a section heading.
public struct GameListGrid {
    public struct Row {
        public let indices: Range<Int>
    }
    public let columns: Int
    public let targets: [GameFrontEnd.Target]
    public let headings: [(String, CGRect)]
    public let rows: [Row]
    public let height: CGFloat

    public init(actions: [GameFrontEnd.Action], width: CGFloat, columnsEnabled: Bool = true,
                maximumColumns: Int = 3, minimumColumnWidth: CGFloat = 260,
                gap: CGFloat = 12, rowGap: CGFloat = 8, minimumHeight: CGFloat = 52,
                captionInset: CGFloat = 48, rowHeadings: [String: String] = [:],
                sectionGap: CGFloat = 12, headingGap: CGFloat = 8,
                groupStarts: Set<String> = [], alignColumns: Bool = false,
                font: ClassicMacUserInterface.Font? = nil, textScale: CGFloat = 1) {
        var targets: [GameFrontEnd.Target] = [], headings: [(String, CGRect)] = [], rows: [Row] = []
        func textInset(_ action: GameFrontEnd.Action) -> CGFloat {
            captionInset + (action.toggleValue == nil ? 0 : 28) + (action.portrait == nil ? 0 : 36)
        }
        func minimumWidth(_ actions: ArraySlice<GameFrontEnd.Action>) -> CGFloat {
            let longestWord = actions.map { action in
                (action.visibleTitle.split(whereSeparator: \.isWhitespace).map {
                    GameTextLayout.width(of: String($0), font: font) * textScale
                }.max() ?? 0) + textInset(action)
            }.max() ?? 0
            return max(minimumColumnWidth, longestWord)
        }
        let sharedMinimum = alignColumns ? minimumWidth(actions[...]) : nil
        let starts = actions.indices.filter { $0 == 0 || rowHeadings[actions[$0].id] != nil || groupStarts.contains(actions[$0].id) }
        var y: CGFloat = 0
        var maximumUsedColumns = 1
        for (sectionIndex, sectionStart) in starts.enumerated() {
            let sectionEnd = sectionIndex + 1 < starts.count ? starts[sectionIndex + 1] : actions.count
            let minimum = sharedMinimum ?? minimumWidth(actions[sectionStart..<sectionEnd])
            let fitting = max(1, Int((max(0, width) + gap) / (minimum + gap)))
            let tracks = columnsEnabled ? max(1, min(maximumColumns, fitting)) : 1
            let columns = min(tracks, sectionEnd - sectionStart)
            maximumUsedColumns = max(maximumUsedColumns, columns)
            if let title = rowHeadings[actions[sectionStart].id] {
                y += sectionGap
                let height = GameTextLayout.height(title, width: width, font: font)
                headings.append((title, CGRect(x: 0, y: y, width: width, height: height)))
                y += height + headingGap
            } else if sectionIndex > 0 {
                y += sectionGap
            }
            var start = sectionStart
            while start < sectionEnd {
                let remaining = sectionEnd - start
                let remainingRows = (remaining + columns - 1) / columns
                let count = (remaining + remainingRows - 1) / remainingRows
                let end = start + count
                let usedTracks = alignColumns ? tracks : count
                let cell = (width - CGFloat(usedTracks - 1) * gap) / CGFloat(usedTracks)
                let height = max(minimumHeight, actions[start..<end].map {
                    ceil(GameTextLayout.height($0.visibleTitle, width: max(1, cell - textInset($0)) / textScale,
                                               font: font) * textScale) + 12
                }.max() ?? minimumHeight)
                for index in start..<end {
                    targets.append(.init(action: actions[index], frame: CGRect(x: CGFloat(index - start) * (cell + gap),
                        y: y, width: cell, height: height)))
                }
                rows.append(Row(indices: start..<end))
                y += height + rowGap
                start = end
            }
        }
        self.columns = maximumUsedColumns
        self.targets = targets
        self.headings = headings
        self.rows = rows
        self.height = max(0, y - rowGap)
    }
}
