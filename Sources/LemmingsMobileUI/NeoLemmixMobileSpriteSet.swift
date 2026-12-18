import Foundation
import NxlvKit

struct NeoLemmixMobileSpriteFrame {
    let rgba: [UInt8]
    let width: Int
    let height: Int
    let footX: Int
    let footY: Int
}

/// The scene uses one output scale for both layers, even when only one has 2× artwork.
final class NeoLemmixMobileSpriteSet {
    private let pixels: NeoLemmixSpritePixels
    private var enlarged: [String: NeoLemmixMobileSpriteFrame] = [:]

    init(stylesRootURL: URL, themeStyle: String, macArtwork: ClassicMacArtwork? = nil,
         classicAssets: ClassicMainDATAssets? = nil) throws {
        pixels = try NeoLemmixSpritePixels(stylesRootURL: stylesRootURL, themeStyle: themeStyle,
                                          macArtwork: macArtwork, classicAssets: classicAssets)
    }

    func exitingShift(in level: NxlvRenderedLevel, lemming: NeoLemmixLemming, artwork: NeoLemmixArtwork) -> Int {
        guard lemming.action == .exiting, artwork.terrain.usesMac else { return 0 }
        return pixels.exitingShift(in: level, footX: lemming.position.x, footY: lemming.position.y,
                                   direction: lemming.direction, source: artwork.sprites)
    }

    func frame(action: NeoLemmixAction, direction: NeoLemmixDirection,
               animationFrame: Int, traits: Set<NeoLemmixTrait>,
               artwork: NeoLemmixArtwork = .init(.standard), backpacks: Bool = false) -> NeoLemmixMobileSpriteFrame? {
        guard let frame = pixels.frame(action: action, direction: direction, animationFrame: animationFrame,
                                       traits: traits, source: artwork.sprites, backpacks: backpacks) else { return nil }
        if frame.pixelScale == artwork.pixelScale {
            return .init(rgba: frame.rgba, width: frame.width, height: frame.height,
                         footX: frame.footX, footY: frame.footY)
        }
        if let cached = enlarged[frame.cacheKey] { return cached }
        let rgba = NeoLemmixMacArtwork.doubled(frame.rgba, width: frame.width, height: frame.height)
        let result = NeoLemmixMobileSpriteFrame(rgba: rgba, width: frame.width * 2, height: frame.height * 2,
                                                footX: frame.footX * 2, footY: frame.footY * 2)
        if enlarged.count < 4096 { enlarged[frame.cacheKey] = result }
        return result
    }
}
