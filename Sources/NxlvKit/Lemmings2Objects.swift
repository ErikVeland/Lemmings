import Foundation

/// Resolves native component positions and trigger bitfields before simulation.
public struct Lemmings2Objects: Sendable {
    public struct Part: Sendable {
        public let objectIndex: Int
        public let type: Int
        public let x: Int
        public let y: Int
        public let component: Lemmings2Style.Component
        public let frames: [Lemmings2SpriteFrame]
        public let trigger: Lemmings2Runtime.Rect?

        var replacesMapTiles: Bool { component.graphicsFlags & 0xa0 == 0 }
        private var isDestructibleMapTile: Bool { replacesMapTiles && component.solidity & 0x50 == 0 }

        /// Draw static, destructible tiles through the live terrain so cuts stay visible.
        public var drawsSeparatelyFromTerrain: Bool {
            !isDestructibleMapTile || frames.count != 1 || type == 1 || type == 7
        }

        public func clippedArtwork(_ frame: Lemmings2SpriteFrame, atX x: Int, y: Int,
                                   in game: Lemmings2Runtime) -> Lemmings2SpriteFrame? {
            guard isDestructibleMapTile, game.terrainRevision != 0 else { return nil }
            let original = game.configuration
            var opaque = frame.opaque
            var clipped = false
            for row in 0..<frame.height where (0..<original.height).contains(y + row) {
                for column in 0..<frame.width where (0..<original.width).contains(x + column) {
                    let source = row * frame.width + column
                    let destination = (y + row) * original.width + x + column
                    if opaque[source], original.solid[destination],
                       !game.isSolid(x + column, y + row) || original.pixels[destination] != game.pixels[destination] {
                        opaque[source] = false
                        clipped = true
                    }
                }
            }
            guard clipped else { return nil }
            return Lemmings2SpriteFrame(x: frame.x, y: frame.y, width: frame.width, height: frame.height,
                                        pixels: frame.pixels, opaque: opaque)
        }
    }
    public let parts: [Part]

    public static func trigger(flags: Int, interaction: Int, x: Int, y: Int) -> Lemmings2Runtime.Rect? {
        let mode = flags & 0x18
        guard flags & 0xc000 != 0xc000,
              mode == 0x10 || (mode == 8 && ([2,5].contains(interaction) || (6...12).contains(interaction))) else { return nil }
        let size = (flags >> 12) & 3
        if size == 0 { return .init(x: x, y: y, width: 16, height: 8) }
        let cx = (flags >> 5) & 15, cy = (flags >> 9) & 7
        let radius = [0, 0, 2, 4][size]
        let left = max(0, cx - radius), top = max(0, cy - radius)
        return .init(x: x + left, y: y + top,
                     width: min(15, cx + radius) - left + 1,
                     height: min(7, cy + radius) - top + 1)
    }

    public init(level: Lemmings2Level, style: Lemmings2Style) throws {
        var result: [Part] = []
        var animations: [Int: [Lemmings2SpriteFrame]] = [:]
        for (index, placed) in level.objects.enumerated() where placed.identifier != 65535 {
            guard style.objects.indices.contains(placed.identifier) else {
                throw SequelDataError.invalid(L10n.text("Unknown native L2 object."))
            }
            let object = style.objects[placed.identifier]
            // Terrain decoding removes one 16-pixel column and two 8-pixel rows.
            // Native object coordinates include that same border.
            let originX = placed.x - 16, originY = placed.y - 16
            var previousX = originX, previousY = originY
            for c in object.components {
                // L2.RKO 178f–183d: 0x80 uses the preceding X and 0x40
                // uses the preceding Y. Repeated parts use record deltas,
                // independent of sprite dimensions.
                let relativeX = c.positioningFlags & 0x80 != 0
                let relativeY = c.positioningFlags & 0x40 != 0
                let repeatedX = c.positioningFlags & 0x20 != 0
                let repeatedY = c.positioningFlags & 0x10 != 0
                let columns = repeatedX ? placed.parameter1 + 1 : 1
                let rows = repeatedY ? placed.parameter2 + 1 : 1
                guard columns <= 256, rows <= 256, columns * rows <= 4096, result.count + columns * rows <= 16384 else {
                    throw SequelDataError.invalid(L10n.text("Native L2 object extension exceeds the safety limit."))
                }
                let frames: [Lemmings2SpriteFrame]
                if c.graphicsFlags & 0x80 != 0 { frames = [] }
                else {
                    let special = c.graphicsFlags & 0x20 != 0
                    let key = c.graphics + (special ? 256 : 0)
                    if animations[key] == nil {
                        animations[key] = try special ? style.specialAnimation(c.graphics) : style.animation(c.graphics).map {
                            Lemmings2SpriteFrame(x: 0, y: 0, width: $0.width, height: $0.height,
                                pixels: $0.pixels, opaque: $0.pixels.map { $0 != 0 })
                        }
                    }
                    frames = animations[key]!
                }
                let initialX = previousX
                var rowY = repeatedY ? previousY : (relativeY ? previousY : originY) + c.y
                for _ in 0..<rows {
                    var columnX = repeatedX ? initialX : (relativeX ? initialX : originX) + c.x
                    for _ in 0..<columns {
                        if repeatedX && relativeX { columnX += c.x }
                        result.append(Part(objectIndex:index,type:object.type,x:columnX,y:rowY,
                            component:c,frames:frames,
                            trigger:Self.trigger(flags:c.triggerFlags,interaction:c.interaction,x:columnX,y:rowY)))
                        previousX = columnX; previousY = rowY
                    }
                    if repeatedY {
                        previousX = initialX
                        if relativeY { rowY += c.y }
                        previousY = rowY
                    }
                }
            }
        }
        parts = result
    }
}
