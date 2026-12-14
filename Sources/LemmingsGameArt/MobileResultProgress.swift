import CoreGraphics
import Foundation
import LemmingsAppCore
import NxlvKit

/// A read-only snapshot of the active save and public aggregate stats.
public struct MobileResultProgress: Equatable, Sendable {
    public let cleared: GoldenPathPosition?
    public let marker: GoldenPathPosition?
    public let markerDate: Date?
    public let hotSeat: Bool
    public let counterLines: [String]

    public init(cleared: GoldenPathPosition?, marker: GoldenPathMarkerFeed.Snapshot,
                hotSeat: Bool, counters: SavedLemmingsCounter) {
        self.cleared = cleared
        self.hotSeat = hotSeat
        counterLines = counters.resultLines
        let published: GoldenPathMarker?
        let date: Date?
        switch marker {
        case .current(let value): published = value; date = nil
        case .cached(let value): published = value; date = value.publishedAt
        case .unavailable: published = nil; date = nil
        }
        if let cleared, GoldenPathProgress.compare(player: cleared, benchmark: published) != .unavailable {
            self.marker = published?.position
            markerDate = date
        } else {
            self.marker = nil
            markerDate = nil
        }
    }

    private var routeRows: [Row] {
        let title = Row(L10n.text("Golden Path"), palette: .gold)
        let player = hotSeat ? L10n.text("This Hot Seat") : L10n.text("Your profile")
        let benchmark = GoldenPathComparisonText.playtesters
        var rows = [title]
        if let cleared {
            rows.append(progressRow(player, position: cleared, palette: .gold))
            if let marker {
                rows.append(progressRow(benchmark, position: marker))
                if let markerDate {
                    rows.append(.init(L10n.text("Last published") + "  " + markerDate.formatted(.dateTime.day().month(.abbreviated).year())))
                }
            } else {
                rows.append(.init(benchmark + "  " + L10n.text("Unavailable")))
            }
        } else {
            rows.append(.init(L10n.text("Journey is unavailable")))
        }
        return rows
    }

    private func progressRow(_ label: String, position: GoldenPathPosition,
                             palette: GameMenuTypography.Palette = .blue) -> Row {
        guard let count = position.totalClears else {
            // A legacy marker contains no evidence of clears beyond its contiguous prefix.
            return .init(label + "  " + L10n.text("Unavailable"), palette: palette)
        }
        return .init(label + "  " + "\(count)/\(position.slotCount)", position: position, palette: palette)
    }

    private var totalsRows: [Row] {
        [Row(L10n.text("Lemmings saved"), palette: .green)] + counterLines.map { Row($0) }
    }

    public enum Arrangement { case stacked, columns }
    private func columns(width: CGFloat, arrangement: Arrangement) -> [(rows: [Row], x: CGFloat, width: CGFloat)] {
        let inner = max(1, width - 20)
        guard arrangement == .columns, inner >= 530 else { return [(routeRows + totalsRows, 10, inner)] }
        let routeWidth = floor((inner - 24) * 0.6)
        return [(routeRows, 10, routeWidth), (totalsRows, 34 + routeWidth, inner - routeWidth - 24)]
    }

    private struct Row {
        var text: String
        var position: GoldenPathPosition?
        var palette: GameMenuTypography.Palette
        init(_ text: String, position: GoldenPathPosition? = nil, palette: GameMenuTypography.Palette = .blue) {
            self.text = text; self.position = position; self.palette = palette
        }
        func height(width: CGFloat) -> CGFloat {
            GameTextLayout.height(text, width: width) + (position == nil ? 4 : 13)
        }
    }

    public var accessibilityText: String {
        (routeRows + totalsRows).map(\.text).joined(separator: ". ")
    }

    public func height(width: CGFloat, arrangement: Arrangement = .stacked) -> CGFloat {
        14 + (columns(width: width, arrangement: arrangement).map { column in
            column.rows.reduce(CGFloat.zero) { $0 + $1.height(width: column.width) }
        }.max() ?? 0)
    }

    public func draw(in frame: CGRect, typography: GameMenuTypography?, arrangement: Arrangement = .stacked,
                     context: CGContext) {
        context.setFillColor(CGColor(red: 0.09, green: 0.10, blue: 0.12, alpha: 1))
        context.fill(frame)
        context.setStrokeColor(CGColor(red: 0.40, green: 0.34, blue: 0.21, alpha: 1))
        context.stroke(frame.insetBy(dx: 0.5, dy: 0.5), width: 1)
        let content = columns(width: frame.width, arrangement: arrangement)
        if let totals = content.dropFirst().first {
            context.setFillColor(CGColor(red: 0.40, green: 0.34, blue: 0.21, alpha: 0.55))
            context.fill(CGRect(x: frame.minX + totals.x - 12, y: frame.minY + 10, width: 1, height: frame.height - 20))
        }
        for column in content {
            drawRows(column.rows, x: frame.minX + column.x, y: frame.minY + 7,
                     width: column.width, typography: typography,
                     fallbackScale: arrangement == .columns ? 2 : 1, context: context)
        }
    }

    private func drawRows(_ rows: [Row], x: CGFloat, y: CGFloat, width: CGFloat,
                          typography: GameMenuTypography?, fallbackScale: CGFloat, context: CGContext) {
        var y = y
        for row in rows {
            let textHeight = GameTextLayout.height(row.text, width: width)
            let box = CGRect(x: x, y: y, width: width, height: textHeight)
            if let typography {
                GameTextLayout.draw(row.text, in: box, typography: typography, palette: row.palette,
                                    alignment: .left, context: context)
            } else {
                GamePixelTypography.draw(GamePresentationText.display(row.text), in: box, context: context,
                                         typography: nil, palette: row.palette == .blue ? .blue : .green,
                                         maximumScale: fallbackScale, alignment: .left)
            }
            if let position = row.position {
                let track = CGRect(x: x, y: y + textHeight + 3, width: width, height: 6)
                let fraction = CGFloat(position.totalClears ?? 0) / CGFloat(position.slotCount)
                context.setFillColor(CGColor(red: 0.23, green: 0.23, blue: 0.27, alpha: 1))
                context.fill(track)
                context.setFillColor(row.palette == .gold
                    ? CGColor(red: 0.96, green: 0.73, blue: 0.31, alpha: 1)
                    : CGColor(red: 0.44, green: 0.72, blue: 0.94, alpha: 1))
                context.fill(CGRect(x: track.minX, y: track.minY, width: track.width * fraction, height: track.height))
            }
            y += row.height(width: width)
        }
    }
}
