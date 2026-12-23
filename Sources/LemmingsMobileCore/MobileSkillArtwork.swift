import Foundation
import CoreGraphics
import NxlvKit

/// Shared toolbar art for NeoLemmix and Chronicles; native engine controls remain unchanged.
public enum MobileSkillArtwork {
    public static func pixelFrame(_ image: CGImage) -> MobilePixelFrame? {
        let w = image.width, h = image.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let ready = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let cg = CGContext(data: buffer.baseAddress, width: w, height: h,
                bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            cg.interpolationQuality = .none
            cg.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ready else { return nil }
        // MobilePixelFrame stores straight RGBA; restore unassociated channel values.
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let a = Int(bytes[i + 3])
            if a > 0 && a < 255 {
                for j in 0..<3 { bytes[i+j] = UInt8(min(255, (Int(bytes[i+j])*255 + a/2)/a)) }
            }
        }
        return try? MobilePixelFrame(width: w, height: h, rgba: Data(bytes))
    }

    public static func chroniclesSkillArt(_ tile: MobilePixelFrame) -> MobilePixelFrame? {
        guard tile.width == 35, tile.height == 40, tile.rgba.count == 35 * 40 * 4 else { return nil }
        var pixels = [UInt8](tile.rgba)
        let w = tile.width, h = tile.height
        func color(_ x: Int, _ y: Int) -> UInt32 {
            let i = (y * w + x) * 4
            return UInt32(pixels[i]) << 16 | UInt32(pixels[i+1]) << 8 | UInt32(pixels[i+2])
        }
        let background = Set([color(4,4), color(33,4)])
        // Skip the original one-to-three pixel outer button bevel.
        let left = 3, right = 32, top = 3, bottom = 36
        var visited = Set<Int>()
        var queue = [Int]()
        func enqueue(_ x: Int, _ y: Int) {
            guard x >= left, x <= right, y >= top, y <= bottom,
                  background.contains(color(x,y)) else { return }
            let i = y*w+x
            if visited.insert(i).inserted { queue.append(i) }
        }
        for x in left...right { enqueue(x,top); enqueue(x,bottom) }
        for y in top...bottom { enqueue(left,y); enqueue(right,y) }
        var head = 0
        while head < queue.count {
            let i = queue[head]; head += 1
            let x = i % w, y = i / w
            enqueue(x-1,y); enqueue(x+1,y); enqueue(x,y-1); enqueue(x,y+1)
        }
        var minX = w, maxX = -1, minY = h, maxY = -1
        for y in 0..<h { for x in 0..<w {
            let i = y*w+x
            if x < left || x > right || y < top || y > bottom || visited.contains(i) {
                pixels[i*4+3] = 0
            }
            if pixels[i*4+3] != 0 {
                minX = min(minX,x); maxX = max(maxX,x); minY = min(minY,y); maxY = max(maxY,y)
            }
        }}
        guard maxX >= minX, maxY >= minY,
              let result = try? MobilePixelFrame(width:w,height:h,rgba:Data(pixels)) else { return nil }
        return try? result.cropped(around: .init(x: Double(minX+maxX+1)/2,y: Double(minY+maxY+1)/2),
                                   width:maxX-minX+1,height:maxY-minY+1)
    }

    public static func neoSkillIcons(_ controls: [NeoLemmixSkill], styles: URL, theme: String) -> [MobilePixelFrame?] {
        guard !controls.isEmpty,
              let pixels = try? NeoLemmixSpritePixels(stylesRootURL: styles, themeStyle: theme) else { return [] }
        return controls.map { skill in
            // Representative poses mirror the desktop NeoLemmix skill panel.
            let pose: (NeoLemmixAction, Int, NeoLemmixDirection) = switch skill {
            case .walker, .cloner: (.walking, 1, .right)
            case .jumper: (.jumping, 0, .right)
            case .shimmier: (.shimmying, 1, .right)
            case .slider: (.sliding, 0, .left)
            case .climber: (.climbing, 3, .right)
            case .swimmer: (.swimming, 2, .right)
            case .floater: (.floating, 4, .right)
            case .glider: (.gliding, 4, .right)
            case .disarmer: (.disarming, 6, .right)
            case .bomber: (.ohNo, 7, .right)
            case .stoner: (.stoneFinish, 0, .right)
            case .blocker: (.blocking, 0, .right)
            case .platformer: (.platforming, 1, .right)
            case .builder: (.building, 1, .right)
            case .stacker: (.stacking, 0, .right)
            case .laserer: (.lasering, 0, .right)
            case .basher: (.bashing, 0, .right)
            case .fencer: (.fencing, 1, .right)
            case .miner: (.mining, 12, .right)
            case .digger: (.digging, 4, .right)
            }
            func image(_ direction: NeoLemmixDirection) -> CGImage? {
                for source in [NeoLemmixArtwork.Source.hr, .standard] {
                    if let frame = pixels.frame(action: pose.0, direction: direction, animationFrame: pose.1,
                                                traits: [], source: source) { return frame.image }
                }
                return nil
            }
            guard let primary = image(pose.2) else { return nil }
            guard skill == .cloner, let secondary = image(.left) else { return pixelFrame(primary) }
            let width = primary.width + secondary.width
            let height = max(primary.height, secondary.height)
            guard let cg = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return pixelFrame(primary) }
            cg.interpolationQuality = .none
            cg.draw(secondary, in: CGRect(x: 0, y: 0, width: secondary.width, height: secondary.height))
            cg.draw(primary, in: CGRect(x: secondary.width, y: 0, width: primary.width, height: primary.height))
            return pixelFrame(cg.makeImage() ?? primary)
        }
    }

}
