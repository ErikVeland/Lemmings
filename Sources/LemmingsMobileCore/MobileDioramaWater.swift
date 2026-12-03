enum MobileDioramaWater {
    static func chronicles(_ attributes: [UInt16], width: Int, height: Int, in area: MobileRect) -> [MobileDioramaProp] {
        guard area.minX.isFinite, area.minY.isFinite, area.maxX.isFinite, area.maxY.isFinite else { return [] }
        let left = Int(max(0, min(Double(width), area.minX.rounded(.down))))
        let right = Int(max(0, min(Double(width), area.maxX.rounded(.up))))
        let top = Int(max(0, min(Double(height), area.minY.rounded(.down))))
        let bottom = Int(max(0, min(Double(height), area.maxY.rounded(.up))))
        guard left < right, top < bottom else { return [] }

        var result: [MobileDioramaProp] = []
        var open: [Range<Int>: Int] = [:]
        for x in left..<right {
            var next: [Range<Int>: Int] = [:]
            var y = top
            while y < bottom {
                guard attributes[y * width + x] & 0x0800 != 0 else { y += 1; continue }
                let start = y
                repeat { y += 1 } while y < bottom && attributes[y * width + x] & 0x0800 != 0
                let span = start..<y
                next[span] = open.removeValue(forKey: span) ?? x
            }
            for (span, start) in open {
                result.append(.init(.water, x: start, y: span.lowerBound, width: x - start, height: span.count))
            }
            open = next
        }
        for (span, start) in open {
            result.append(.init(.water, x: start, y: span.lowerBound, width: right - start, height: span.count))
        }
        return result.sorted { ($0.bounds.y, $0.bounds.x) < ($1.bounds.y, $1.bounds.x) }
    }
}
