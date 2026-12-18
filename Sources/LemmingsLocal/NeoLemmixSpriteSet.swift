#if os(macOS)
import AppKit
import ImageIO
import NxlvKit

/// AppKit images and skill icons share the game renderer’s sprite pixels.
final class NeoLemmixSpriteSet {
  struct Frame {
    let image: NSImage
    let pixels: NeoLemmixSpritePixels.Frame
    var rgba: [UInt8] { pixels.rgba }
    var width: Int { pixels.width }
    var height: Int { pixels.height }
    var footX: Int { pixels.footX }
    var footY: Int { pixels.footY }
    var cacheKey: String { pixels.cacheKey }
    var pixelScale: Int { pixels.pixelScale }
  }

  private let pixels: NeoLemmixSpritePixels
  private var frameCache: [String: Frame] = [:]
  @MainActor private var skillImages: [NeoLemmixSkill: NSImage] = [:]
  var usesNeoLemmixHR = false {
    didSet { if usesNeoLemmixHR != oldValue { frameCache.removeAll(); clearSkillImages = true } }
  }
  var usesMacArtwork = false {
    didSet { if usesMacArtwork != oldValue { frameCache.removeAll(); clearSkillImages = true } }
  }
  private var clearSkillImages = false

  init(stylesRootURL: URL, themeStyle: String, macArtwork: ClassicMacArtwork? = nil, classicAssets: ClassicMainDATAssets? = nil) throws {
    pixels = try NeoLemmixSpritePixels(stylesRootURL: stylesRootURL, themeStyle: themeStyle,
      macArtwork: macArtwork, classicAssets: classicAssets)
  }

  private var source: NeoLemmixArtwork.Source {
    usesMacArtwork ? .macintosh : usesNeoLemmixHR ? .hr : .standard
  }

  func exitingShift(in level: NxlvRenderedLevel, footX: Int, footY: Int, direction: NeoLemmixDirection) -> Int {
    pixels.exitingShift(in: level, footX: footX, footY: footY, direction: direction, source: source)
  }

  func frame(action: NeoLemmixAction, direction: NeoLemmixDirection, animationFrame: Int,
             traits: Set<NeoLemmixTrait>, backpacks: Bool = false) -> Frame? {
    guard let f = pixels.frame(action: action, direction: direction, animationFrame: animationFrame,
                               traits: traits, source: source, backpacks: backpacks) else { return nil }
    if let cached = frameCache[f.cacheKey] { return cached }
    let size = NSSize(width: CGFloat(f.width) / CGFloat(f.pixelScale), height: CGFloat(f.height) / CGFloat(f.pixelScale))
    let frame = Frame(image: NSImage(cgImage: f.image, size: size), pixels: f)
    if frameCache.count < 4096 { frameCache[f.cacheKey] = frame }
    return frame
  }

  func stonerTerrain() -> NSImage? {
    pixels.stonerTerrainImage.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
  }

  func stonerTerrainPixels() -> (rgba: [UInt8], width: Int, height: Int)? { pixels.stonerTerrainPixels() }

  @MainActor func skillIcon(named name: String) -> NSImage? {
    if clearSkillImages { skillImages.removeAll(); clearSkillImages = false }
    guard let skill = NeoLemmixSkill(rawValue: name.lowercased()) else { return nil }
    if let image = skillImages[skill] { return image }
    let poses: [(NeoLemmixAction, Int, NeoLemmixDirection, Int, Int)]
    switch skill {
    case .walker: poses = [(.walking, 1, .right, 11, 18)]
    case .jumper: poses = [(.jumping, 0, .right, 11, 16)]
    case .shimmier: poses = [(.shimmying, 1, .right, 11, 15)]
    case .slider: poses = [(.sliding, 0, .left, 9, 17)]
    case .climber: poses = [(.climbing, 3, .right, 14, 18)]
    case .swimmer: poses = [(.swimming, 2, .right, 12, 13)]
    case .floater: poses = [(.floating, 4, .right, 10, 25)]
    case .glider: poses = [(.gliding, 4, .right, 10, 25)]
    case .disarmer: poses = [(.disarming, 6, .right, 9, 16)]
    case .bomber: poses = [(.ohNo, 7, .right, 11, 16)]
    case .stoner: poses = [(.stoneFinish, 0, .right, 12, 18)]
    case .blocker: poses = [(.blocking, 0, .right, 11, 18)]
    case .platformer: poses = [(.platforming, 1, .right, 11, 15)]
    case .builder: poses = [(.building, 1, .right, 11, 16)]
    case .stacker: poses = [(.stacking, 0, .right, 11, 17)]
    case .laserer: poses = [(.lasering, 0, .right, 12, 17)]
    case .basher: poses = [(.bashing, 0, .right, 12, 17)]
    case .fencer: poses = [(.fencing, 1, .right, 11, 17)]
    case .miner: poses = [(.mining, 12, .right, 8, 17)]
    case .digger: poses = [(.digging, 4, .right, 12, 15)]
    case .cloner: poses = [(.walking, 1, .left, 10, 18), (.walking, 1, .right, 13, 18)]
    }
    // Crop single poses directly so a 1× display cannot discard the eye pixel.
    if usesMacArtwork || usesNeoLemmixHR, poses.count == 1, ![.platformer, .stacker, .builder].contains(skill),
       let (action, tick, direction, _, _) = poses.first,
       usesNeoLemmixHR || pixels.hasMacPose(action),
       let sprite = frame(action: action, direction: direction, animationFrame: tick, traits: []) {
      return croppedIcon(sprite.image, skill: skill)
    }
    let scale: CGFloat = usesMacArtwork || usesNeoLemmixHR ? 2 : 1
    let canvas = NSImage(size: NSSize(width: 24 * scale, height: 24 * scale))
    canvas.lockFocusFlipped(true)
    NSGraphicsContext.current?.cgContext.scaleBy(x: scale, y: scale)
    for (action, tick, direction, x, y) in poses {
      guard let frame = frame(action: action, direction: direction, animationFrame: tick, traits: []) else { continue }
      frame.image.draw(in: CGRect(x: CGFloat(x) - CGFloat(frame.footX) / CGFloat(frame.pixelScale), y: CGFloat(y) - CGFloat(frame.footY) / CGFloat(frame.pixelScale), width: frame.image.size.width, height: frame.image.size.height),
        from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
        hints: [.interpolation: NSImageInterpolation.none.rawValue])
    }
    let bricks: [(Int, Int)]
    switch skill {
    case .platformer: bricks = stride(from: 6, through: 14, by: 2).map { ($0, 15) }
    case .builder: bricks = [(8, 17), (10, 16), (12, 15), (14, 14)]
    case .stacker: bricks = (12...17).map { (13, $0) }
    default: bricks = []
    }
    let skillBrickColor = pixels.skillBrickColor
    NSColor(calibratedRed: CGFloat((skillBrickColor >> 16) & 255) / 255,
      green: CGFloat((skillBrickColor >> 8) & 255) / 255,
      blue: CGFloat(skillBrickColor & 255) / 255, alpha: 1).setFill()
    for (x, y) in bricks { CGRect(x: x, y: y, width: 2, height: 1).fill() }
    canvas.unlockFocus()
    canvas.size = NSSize(width: 24, height: 24)
    return croppedIcon(canvas, skill: skill)
  }

  @MainActor private func croppedIcon(_ canvas: NSImage, skill: NeoLemmixSkill) -> NSImage? {
    guard let cg = canvas.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
    let bitmap = NSBitmapImageRep(cgImage: cg)
    var left = cg.width, top = cg.height, right = -1, bottom = -1
    for y in 0..<cg.height { for x in 0..<cg.width {
      if (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0 {
        left = min(left, x); right = max(right, x)
        top = min(top, y); bottom = max(bottom, y)
      }
    } }
    guard right >= left, bottom >= top,
      let cropped = cg.cropping(to: CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)) else { return nil }
    let image = NSImage(cgImage: cropped, size: NSSize(width: CGFloat(cropped.width) * canvas.size.width / CGFloat(cg.width),
      height: CGFloat(cropped.height) * canvas.size.height / CGFloat(cg.height)))
    skillImages[skill] = image
    return image
  }

}
#endif
