import LemmingsMobileCore

struct DioramaSection {
    static let horizontalStride = 320
    static let verticalStride = 144
    static let maximumWidth = 352
    static let maximumHeight = 176

    let x: Int
    let y: Int
    let width: Int
    let height: Int

    var bounds: MobileRect { .init(x: Double(x), y: Double(y), width: Double(width), height: Double(height)) }

    func contains(_ point: MobilePoint) -> Bool {
        point.x >= Double(x) && point.x < Double(x + width) && point.y >= Double(y) && point.y < Double(y + height)
    }

    static func columns(width: Int) -> Int {
        max(1, (max(0, width - maximumWidth) + horizontalStride - 1) / horizontalStride + 1)
    }

    static func rows(height: Int) -> Int {
        max(1, (max(0, height - maximumHeight) + verticalStride - 1) / verticalStride + 1)
    }

    static func index(at point: MobilePoint, size: MobileSize) -> Int {
        let columns = columns(width: Int(size.width))
        let rows = rows(height: Int(size.height))
        let column = min(columns - 1, max(0, Int(point.x) / horizontalStride))
        let row = min(rows - 1, max(0, Int(point.y) / verticalStride))
        return row * columns + column
    }

    init(width: Int, height: Int, index: Int) {
        let columns = Self.columns(width: width)
        let row = min(max(0, index / columns), Self.rows(height: height) - 1)
        let column = max(0, index % columns)
        x = min(column * Self.horizontalStride, max(0, width - Self.maximumWidth))
        y = min(row * Self.verticalStride, max(0, height - Self.maximumHeight))
        self.width = min(Self.maximumWidth, width - x)
        self.height = min(Self.maximumHeight, height - y)
    }
}
