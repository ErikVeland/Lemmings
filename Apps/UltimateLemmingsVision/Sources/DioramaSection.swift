import LemmingsMobileCore

struct DioramaSection {
    static let horizontalStride = 320
    static let maximumWidth = 352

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

    /// Older checkpoints stored a row-major tile. The column survives the migration.
    static func restoredColumn(from storedIndex: Int, width: Int) -> Int {
        max(0, storedIndex) % columns(width: width)
    }

    static func index(at point: MobilePoint, size: MobileSize) -> Int {
        min(columns(width: Int(size.width)) - 1, max(0, Int(point.x) / horizontalStride))
    }

    /// Horizontal pages bound wide maps, but the level is never split vertically.
    /// The minimap, actors, gadgets and terrain all use this same footprint.
    init(width: Int, height: Int, index: Int) {
        let columns = Self.columns(width: width)
        let column = min(columns - 1, max(0, index))
        x = min(column * Self.horizontalStride, max(0, width - Self.maximumWidth))
        y = 0
        self.width = min(Self.maximumWidth, width - x)
        self.height = height
    }
}
