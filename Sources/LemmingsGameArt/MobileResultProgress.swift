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

    private var rows: [Row] {
        let title = Row(L10n.text("Golden Path"), palette: .gold)
        let player = hotSeat ? L10n.text("This Hot Seat") : L10n.text("Your profile")
        let benchmark = GoldenPathComparisonText.playtesters
        var rows = [title]
        if let cleared {
            rows.append(.init(player + "  " + "\(cleared.consecutiveClears)/\(cleared.slotCount)",
                              position: cleared, palette: .gold))
            if let marker {
                rows.append(.init(benchmark + "  " + "\(marker.consecutiveClears)/\(marker.slotCount)",
                                  position: marker))
                if let markerDate {
                    rows.append(.init(L10n.text("Last published") + "  " + markerDate.formatted(.dateTime.day().month(.abbreviated).year())))
                }
            } else {
                rows.append(.init(benchmark + "  " + L10n.text("Unavailable")))
            }
        } else {
            rows.append(.init(L10n.text("Journey is unavailable")))
        }
        rows.append(.init(L10n.text("Lemmings saved"), palette: .green))
        rows += counterLines.map { Row($0) }
        return rows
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
        rows.map(\.text).joined(separator: ". ")
    }

    func height(width: CGFloat) -> CGFloat {
        rows.reduce(CGFloat(14)) { $0 + $1.height(width: max(1, width - 20)) }
    }

    public func draw(in frame: CGRect, typography: GameMenuTypography?, context: CGContext) {
        context.setFillColor(CGColor(red: 0.09, green: 0.10, blue: 0.12, alpha: 1))
        context.fill(frame)
        context.setStrokeColor(CGColor(red: 0.40, green: 0.34, blue: 0.21, alpha: 1))
        context.stroke(frame.insetBy(dx: 0.5, dy: 0.5), width: 1)
        let inner = frame.insetBy(dx: 10, dy: 7)
        var y = inner.minY
        for row in rows {
            let textHeight = GameTextLayout.height(row.text, width: inner.width)
            let box = CGRect(x: inner.minX, y: y, width: inner.width, height: textHeight)
            if let typography {
                GameTextLayout.draw(row.text, in: box, typography: typography, palette: row.palette,
                                    alignment: .left, context: context)
            } else {
                GamePixelTypography.draw(GamePresentationText.display(row.text), in: box, context: context,
                                         typography: nil, palette: row.palette == .blue ? .blue : .green,
                                         maximumScale: 1, alignment: .left)
            }
            if let position = row.position {
                let track = CGRect(x: inner.minX, y: y + textHeight + 3, width: inner.width, height: 6)
                let fraction = CGFloat(position.consecutiveClears) / CGFloat(position.slotCount)
                context.setFillColor(CGColor(red: 0.23, green: 0.23, blue: 0.27, alpha: 1))
                context.fill(track)
                context.setFillColor(row.palette == .gold
                    ? CGColor(red: 0.96, green: 0.73, blue: 0.31, alpha: 1)
                    : CGColor(red: 0.44, green: 0.72, blue: 0.94, alpha: 1))
                context.fill(CGRect(x: track.minX, y: track.minY, width: track.width * fraction, height: track.height))
            }
            y += row.height(width: inner.width)
        }
    }
}
