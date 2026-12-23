import Foundation
import NxlvKit

/**
 * Composites native L2 terrain, object and lemming pixels for the mobile view.
 */
public struct Lemmings2MobileSceneRenderer: Sendable {
    private let macTerrain = MobileSequelArtworkCache(capacity: 1)
    private static let macFrames = MobileSequelArtworkCache()
    private let terrainCache = MobileIndexedTerrainCache()
    private let ghostCache = MobileGhostSpriteCache()
    private let spriteCache = MobileSpriteFrameCache()
    private let objects: Lemmings2Objects
    private let animations: [String: [Lemmings2SpriteFrame]]
    private let explosion: Lemmings2Explosion?

    /**
     * Creates a renderer for one decoded native level and its art banks.
     */
    public init(level: Lemmings2Level, style: Lemmings2Style,
                sprites: Lemmings2Sprites, intern: Lemmings2SpecialGraphics? = nil,
                walker: Lemmings2Walker? = nil, explosion: Lemmings2Explosion? = nil) throws {
        objects = try Lemmings2Objects(level: level, style: style)
        var animations = sprites.animations
        if let intern {
            for (name, index) in [("LASER", 16), ("FLAME", 17), ("ROCKET", 8), ("JET", 22),
                                  ("STONE", 7), ("SPEAR", 6), ("ARROW", 2), ("CHAIN", 5),
                                  ("HOOK", 11), ("SMOKE", 21), ("EXPLOSION", 10),
                                  ("COUNTDOWN", 15), ("BALLOON", 0), ("PARACHUTE", 19)] {
                animations[name] = try intern.animation(index)
            }
        }
        if let walker { animations["WALKER"] = walker.frames }
        self.animations = animations
        self.explosion = explosion
    }

    /**
     * Returns the current native playfield as an unscaled RGBA frame.
     */
    public func render(_ runtime: Lemmings2Runtime,
                       highlight: MobileTargetSelection? = nil,
                       ghosts: [MobileReplayGhost<Lemmings2Runtime>] = [], macintosh: Bool = false) throws -> MobilePixelFrame {
        let width = runtime.configuration.width
        let height = runtime.configuration.height
        guard width > 0, height > 0, width <= Int.max / height,
              runtime.pixels.count == width * height,
              runtime.configuration.palette.count >= 128 * 4 else {
            throw MobileSessionError.invalidFrame
        }

        var rgba = terrainCache.frame(pixels: runtime.pixels, palette: runtime.configuration.palette)
        if macintosh {
            rgba = [UInt8](try macTerrain.frame(width: width, height: height, rgba: rgba,
                palette: runtime.configuration.palette, category: .lemmings2Terrain(tribe: runtime.configuration.tribe),
                preservedPixels: runtime.pixels.map { $0 == 0 }).rgba)
        }
        rgba = SceneRasterContext.crop(rgba, width: width * (macintosh ? 2 : 1), height: height * (macintosh ? 2 : 1))
        for part in objects.parts where part.drawsSeparatelyFromTerrain && !part.frames.isEmpty {
            let machine = runtime.machines.first(where: { $0.id == part.objectIndex })
            let placement = machine?.artworkPlacement(special: part.component.graphicsFlags & 0x20 != 0,
                frameCount: part.frames.count)
            let movement = placement?.offsetX ?? 0
            let frameIndex = placement?.frame ?? runtime.objectFrames[part.objectIndex]
                ?? (part.type == 2 ? min(part.frames.count - 1, max(0, runtime.tick - 20))
                    : part.component.graphicsFlags & 0x10 != 0 ? runtime.tick / 2 : 0)
            let frame = part.frames[(frameIndex % part.frames.count + part.frames.count) % part.frames.count]
            let x = part.x + movement + frame.x, y = part.y + frame.y
            let visibleFrame = part.clippedArtwork(frame, atX: x, y: y, in: runtime) ?? frame
            Self.composite(visibleFrame, palette: runtime.configuration.palette, atX: x, y: y,
                           width: width, height: height, category: part.type == 6 ? .liquid : .mechanical, into: &rgba)
        }

        if let flash = animations["EXPLOSION"]?.first {
            for point in runtime.blastFlashes {
                Self.composite(flash, palette: runtime.configuration.palette,
                               atX: point.x + flash.x, y: point.y + flash.y,
                               width: width, height: height, into: &rgba)
            }
        }

        for projectile in runtime.projectiles {
            let name: String
            let offset: Int
            switch projectile.kind {
            case .arrow: name = "ARROW"; offset = 7
            case .stone: name = "STONE"; offset = 0
            case .spear: name = "SPEAR"; offset = 7
            case .bazooka, .mortar: name = "ROCKET"; offset = 1
            }
            if let frames = animations[name], frames.indices.contains(projectile.frame) {
                let frame = frames[projectile.frame]
                Self.composite(frame, palette: runtime.configuration.palette,
                               atX: projectile.x - offset + frame.x,
                               y: projectile.y - offset + frame.y,
                               width: width, height: height, into: &rgba)
            }
        }

        drawGhosts(ghosts, palette: runtime.configuration.palette, width: width, height: height, into: &rgba)

        var crowdShadow = MobileCrowdShadow()
        for lemming in runtime.lemmings where SceneRasterContext.drawActors.wrappedValue && lemming.active && lemming.state != .trapped {
            if lemming.state == .exploding, lemming.age == 16, let flash = animations["EXPLOSION"]?.first {
                Self.composite(flash, palette: runtime.configuration.palette,
                               atX: lemming.x - 13 + flash.x, y: lemming.y - 14 + flash.y,
                               width: width, height: height, into: &rgba)
                continue
            }
            if lemming.state == .exploding, lemming.age >= 17,
               let frames = explosion?.frames, frames.indices.contains(lemming.age - 17) {
                for point in frames[lemming.age - 17] {
                    Self.draw(point.colour, palette: runtime.configuration.palette,
                              atX: lemming.x + point.x, y: lemming.y + point.y,
                              width: width, height: height, into: &rgba)
                }
                continue
            }
            if !MobileArtworkInstallation.nativeActorBodies.wrappedValue {
                drawHeldProjectile(for: lemming, width: width, height: height,
                    palette: runtime.configuration.palette, into: &rgba)
                drawEquipment(for: lemming, width: width, height: height,
                    palette: runtime.configuration.palette, into: &rgba)
                continue
            }
            guard let (pose, frame) = sprite(for: lemming, tribe: runtime.configuration.tribe) else { continue }
            Self.castShadow(frame, atX: lemming.x + pose.offsetX + frame.x,
                y: lemming.y + pose.offsetY + frame.y, width: width, height: height,
                mirrored: pose.mirrored, crowd: &crowdShadow, into: &rgba)
            Self.composite(frame, palette: runtime.configuration.palette,
                           atX: lemming.x + pose.offsetX + frame.x,
                           y: lemming.y + pose.offsetY + frame.y,
                           width: width, height: height, mirrored: pose.mirrored,
                           category: pose.name == "WALKER" ? .lemmings2Walker : .lemmings2Actor, into: &rgba)

            drawHeldProjectile(for: lemming, width: width, height: height,
                palette: runtime.configuration.palette, into: &rgba)
            drawEquipment(for: lemming, width: width, height: height, palette: runtime.configuration.palette,
                          into: &rgba)
            if let ticks = lemming.bombTicks,
               let frames = animations["COUNTDOWN"], frames.indices.contains(ticks >> 4) {
                let number = frames[ticks >> 4]
                let x = [.walking, .running, .falling].contains(lemming.state) ? -8 : pose.offsetX
                Self.composite(number, palette: runtime.configuration.palette,
                               atX: lemming.x + x + number.x,
                               y: lemming.y + pose.offsetY - 7 + number.y,
                               width: width, height: height, into: &rgba)
            }
            if highlight?.id == lemming.id {
                Self.drawSelection(aroundX: lemming.x, y: lemming.y, width: width, height: height, into: &rgba)
            }
        }
        return try MobilePixelFrame(width: width * (macintosh ? 2 : 1), height: height * (macintosh ? 2 : 1), rgba: Data(rgba))
    }

    private func drawHeldProjectile(for lemming: Lemmings2Runtime.Lemming,
                                    width: Int, height: Int, palette: [UInt8], into rgba: inout [UInt8]) {
        if let held = lemming.heldProjectile,
           let frames = animations[held.kind == .spear ? "SPEAR" : "STONE"],
           frames.indices.contains(held.frame) {
            let projectile = frames[held.frame]
            let offset = held.kind == .spear ? 7 : 0
            Self.composite(projectile, palette: palette,
                           atX: held.x - offset + projectile.x,
                           y: held.y - offset + projectile.y,
                           width: width, height: height, into: &rgba)
        }
    }

    private func drawEquipment(for lemming: Lemmings2Runtime.Lemming,
                               width: Int, height: Int, palette: [UInt8], into rgba: inout [UInt8]) {
        let name: String
        let x: Int
        let y: Int
        let phase: Int
        switch lemming.state {
        case .jetPacking:
            name = "JET"; x = lemming.x - 7; y = lemming.y - 2; phase = lemming.age
        case .parachuting:
            name = "PARACHUTE"; x = lemming.x - 8; y = lemming.y - 17; phase = lemming.age
        case .ballooning:
            name = "BALLOON"; x = lemming.x - 7; y = lemming.y - min(32, 25 + lemming.age)
            phase = min(6, lemming.age)
        case .lasering where lemming.work >= 0:
            name = "LASER"; x = lemming.x - 8 + 2 * lemming.direction; y = lemming.y - 17; phase = lemming.age
        case .flaming:
            name = "FLAME"; x = lemming.x - (lemming.direction < 0 ? 32 : 0); y = lemming.y - 12
            phase = lemming.age % 4 + (lemming.direction < 0 ? 4 : 0)
        default: return
        }
        guard let frames = animations[name], !frames.isEmpty else { return }
        let frame = frames[phase % frames.count]
        if name == "LASER" {
            for segment in 0...lemming.work {
                Self.composite(frame, palette: palette, atX: x + frame.x,
                               y: y - segment * 8 + frame.y,
                               width: width, height: height, into: &rgba)
            }
        } else {
            Self.composite(frame, palette: palette, atX: x + frame.x, y: y + frame.y,
                           width: width, height: height, into: &rgba)
        }
    }

    /// Ghosts show the primary lemming sprite only, as on Mac. Equipment and particles stay live-only.
    private func drawGhosts(_ ghosts: [MobileReplayGhost<Lemmings2Runtime>], palette: [UInt8],
                            width: Int, height: Int, into rgba: inout [UInt8]) {
        let scale = SceneRasterContext.doubled(byteCount: rgba.count, width: width, height: height) ? 2 : 1
        for ghost in ghosts where SceneRasterContext.drawActors.wrappedValue {
            for lemming in ghost.state.lemmings where lemming.active && lemming.state != .trapped
                && lemming.state != .exploding {
                guard let (pose, frame) = sprite(for: lemming, tribe: ghost.state.configuration.tribe) else { continue }
                let x = lemming.x + pose.offsetX + frame.x, y = lemming.y + pose.offsetY + frame.y
                let mirrored = pose.mirrored, key = pose.cacheKey
                guard let pixels = ghostCache.ghost(key: "\(scale)/" + key, colour: ghost.colour, sprite: {
                    var sprite = [UInt8](repeating: 0, count: frame.width * frame.height * 4)
                    Self.composite(frame, palette: palette, atX: 0, y: 0, width: frame.width, height: frame.height,
                                   mirrored: mirrored, into: &sprite)
                    if scale == 2, let art = try? Self.macFrames.frame(width: frame.width, height: frame.height,
                        rgba: sprite, palette: palette, category: pose.name == "WALKER" ? .lemmings2Walker : .lemmings2Actor) {
                        return ([UInt8](art.rgba), art.width, art.height)
                    }
                    return (sprite, frame.width, frame.height)
                }) else { continue }
                MobileGhostSpriteCache.blend(pixels, atX: x * scale, y: y * scale, into: &rgba, width: width * scale, height: height * scale)
            }
        }
    }

    public func makeSession(runtime: Lemmings2Runtime, engineFingerprint: String,
                            levelIdentifier: String, levelIndex: Int,
                            levelFingerprint: String,
                            soundBank: Lemmings2SoundBank? = nil,
                            onCompletion: ((Lemmings2Runtime) -> Void)? = nil) -> Lemmings2MobileSession {
        let session = Lemmings2MobileSession(runtime: runtime, engineFingerprint: engineFingerprint,
                              levelIdentifier: levelIdentifier, levelIndex: levelIndex,
                              levelFingerprint: levelFingerprint,
                              renderer: { [self] runtime, highlight in
            try render(runtime, highlight: highlight)
        }, ghostRenderer: { [self] runtime, highlight, ghosts in
            try render(runtime, highlight: highlight, ghosts: ghosts)
        }, soundBank: soundBank, onCompletion: onCompletion)
        session.spriteProvider = spriteHighlight
        session.artworkRenderer = { [self] runtime, highlight, ghosts, mac in
            try render(runtime, highlight: highlight, ghosts: ghosts, macintosh: mac)
        }
        return session
    }

    public func spriteHighlight(_ runtime: Lemmings2Runtime, actor: Int) -> MobileSpriteHighlight? {
        guard let lemming = runtime.lemmings.first(where: { $0.id == actor && $0.active }),
              lemming.state != .trapped, lemming.state != .exploding else { return nil }
        guard let (pose, frame) = sprite(for: lemming, tribe: runtime.configuration.tribe) else { return nil }
        let x = lemming.x + pose.offsetX + frame.x, y = lemming.y + pose.offsetY + frame.y
        let mirrored = pose.mirrored, key = pose.cacheKey
        guard let pixels = spriteCache.frame(key: key, make: {
            var rgba = [UInt8](repeating: 0, count: frame.width * frame.height * 4)
            Self.composite(frame, palette: runtime.configuration.palette, atX: 0, y: 0,
                width: frame.width, height: frame.height, mirrored: mirrored, into: &rgba)
            return try? MobilePixelFrame(width: frame.width, height: frame.height, rgba: Data(rgba))
        }) else { return nil }
        return .init(frame: pixels, rect: .init(x: Double(x), y: Double(y),
            width: Double(frame.width), height: Double(frame.height)), cacheKey: "l2-\(key)", time: nil,
            direction: lemming.direction)
    }

    static func dioramaMotionFrame(for lemming: Lemmings2Runtime.Lemming, tribe: Int) -> Int {
        if lemming.state == .platforming { return lemming.age }
        return Lemmings2ActorPose.select(lemming, tribe: tribe, frameCount: { _ in 16 })?.motionPhase ?? 0
    }

    private func sprite(for lemming: Lemmings2Runtime.Lemming, tribe: Int) -> (Lemmings2ActorPose, Lemmings2SpriteFrame)? {
        guard let pose = Lemmings2ActorPose.select(lemming, tribe: tribe,
            frameCount: { animations[$0]?.count ?? 0 }),
            let frames = animations[pose.name], frames.indices.contains(pose.phase) else { return nil }
        return (pose, frames[pose.phase])
    }

    static func expand(_ indexed: [UInt8], palette: [UInt8]) -> [UInt8] {
        var result = [UInt8](repeating: 255, count: indexed.count * 4)
        for (pixel, value) in indexed.enumerated() {
            let source = Int(value) * 4
            let target = pixel * 4
            result[target] = palette[source]
            result[target + 1] = palette[source + 1]
            result[target + 2] = palette[source + 2]
            result[target + 3] = 255
        }
        return result
    }

    private static func castShadow(_ frame: Lemmings2SpriteFrame, atX x: Int, y: Int,
                                   width: Int, height: Int, mirrored: Bool = false,
                                   crowd: inout MobileCrowdShadow, into rgba: inout [UInt8]) {
        guard frame.opaque.count == frame.width * frame.height else { return }
        let scale = SceneRasterContext.doubled(byteCount: rgba.count, width: width, height: height) ? 2 : 1
        rgba.withUnsafeMutableBytes { pixels in
            crowd.cast(spriteWidth: frame.width * scale, spriteHeight: frame.height * scale, x: x * scale, y: y * scale,
                width: width * scale, height: height * scale, pixels: pixels, opaque: { sx, sy in
                    let sx = sx / scale, sy = sy / scale
                    return frame.opaque[sy * frame.width + (mirrored ? frame.width - sx - 1 : sx)]
                })
        }
    }

    static func composite(_ frame: Lemmings2SpriteFrame, palette: [UInt8],
                                  atX x: Int, y: Int, width: Int, height: Int,
                                  mirrored: Bool = false, category: SequelMacCategory = .sprite, into rgba: inout [UInt8]) {
        let rasterRegion = SceneRasterContext.region(width: width, height: height)
        guard rasterRegion.intersects(x: x, y: y, width: frame.width, height: frame.height) else { return }
        guard frame.width > 0, frame.height > 0,
              frame.pixels.count == frame.width * frame.height,
              frame.opaque.count == frame.pixels.count else { return }
        if SceneRasterContext.doubled(byteCount: rgba.count, width: width, height: height) {
            var pixels = [UInt8](repeating: 0, count: frame.width * frame.height * 4)
            composite(frame, palette: palette, atX: 0, y: 0, width: frame.width, height: frame.height, into: &pixels)
            if let art = try? macFrames.frame(width: frame.width, height: frame.height, rgba: pixels, palette: palette, category: category) {
                MobileSequelArtworkCache.blend(art, x: x * 2, y: y * 2, width: width * 2, height: height * 2, mirrored: mirrored, into: &rgba)
            }
            return
        }
        for sy in 0..<frame.height {
            let dy = y + sy
            guard (0..<height).contains(dy) else { continue }
            for sx in 0..<frame.width {
                let dx = x + (mirrored ? frame.width - sx - 1 : sx)
                guard (0..<width).contains(dx) else { continue }
                let source = sy * frame.width + sx
                guard frame.opaque[source] else { continue }
                let paletteOffset = Int(frame.pixels[source]) * 4
                guard let destination = rasterRegion.offset(x: dx, y: dy) else { continue }
                rgba[destination] = palette[paletteOffset]
                rgba[destination + 1] = palette[paletteOffset + 1]
                rgba[destination + 2] = palette[paletteOffset + 2]
                rgba[destination + 3] = 255
            }
        }
    }

    private static func draw(_ colour: Int, palette: [UInt8], atX x: Int, y: Int,
                             width: Int, height: Int, into rgba: inout [UInt8]) {
        guard (0..<width).contains(x), (0..<height).contains(y), (0..<128).contains(colour) else { return }
        let source = colour * 4
        let scale = SceneRasterContext.doubled(byteCount: rgba.count, width: width, height: height) ? 2 : 1
        let scaledRegion = SceneRasterContext.region(width: width * scale, height: height * scale)
        for dy in 0..<scale { for dx in 0..<scale {
            guard let destination = scaledRegion.offset(x: x * scale + dx, y: y * scale + dy) else { continue }
            rgba[destination] = palette[source]; rgba[destination + 1] = palette[source + 1]
            rgba[destination + 2] = palette[source + 2]; rgba[destination + 3] = 255
        } }
    }

    private static func drawSelection(aroundX x: Int, y: Int, width: Int, height: Int,
                                      into rgba: inout [UInt8]) {
        let colour: (UInt8, UInt8, UInt8) = (255, 255, 0)
        for (px, py) in [(x - 8, y - 12), (x + 7, y - 12), (x - 8, y + 1), (x + 7, y + 1)] {
            guard (0..<width).contains(px), (0..<height).contains(py) else { continue }
            let scale = SceneRasterContext.doubled(byteCount: rgba.count, width: width, height: height) ? 2 : 1
            let scaledRegion = SceneRasterContext.region(width: width * scale, height: height * scale)
            for dy in 0..<scale { for dx in 0..<scale {
                guard let offset = scaledRegion.offset(x: px * scale + dx, y: py * scale + dy) else { continue }
                rgba[offset] = colour.0; rgba[offset + 1] = colour.1; rgba[offset + 2] = colour.2
            } }
        }
    }
}

private extension Lemmings2ActorPose {
    var cacheKey: String {
        name == "WALKER" ? "walker-\(phase)" : "\(name)-\(phase)-\(mirrored)"
    }
}
