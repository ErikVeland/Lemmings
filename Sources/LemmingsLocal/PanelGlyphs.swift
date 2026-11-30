#if os(macOS)
import AppKit
import LemmingsGameArt
import NxlvKit

/// Original Amiga control tiles, with separate glyphs for Resume and Undo.
/// Source pixels use the Amiga panel aspect ratio and a reference-matched colour palette.
enum PanelGlyph: String {
  case nuke
  case pause
  case undo
  case fastForward
  case rewind, stepBackward, stepForward
  case settings, download, hourglass, menu, graphics, ghosts, ghostsHidden, bonusSkill, hints
  case superzoom, levelSkip
  /// Shown on the pause button while the level is held, so the button says
  /// what it will do rather than what it did.
  case play
  /// Plain Amiga panel rock, drawn behind the skill sprites.
  case rock

  private var art: PanelGlyphArt { PanelGlyphArt(rawValue: rawValue)! }
  private var rows: [String] { art.rows }
  private var palette: [Character: (UInt8, UInt8, UInt8)] { art.palette }

  var isOriginalTile: Bool { self == .pause || self == .nuke || self == .rock }

  /// The glyph's own size, before any scaling.
  var pixelSize: (width: Int, height: Int) {
    let rows = self.rows
    return ((rows.first?.count ?? 0) / (isOriginalTile ? 2 : 1), rows.count)
  }

  func fittingSize(in controlSize: CGSize) -> CGSize {
    art.fittingSize(in: controlSize)
  }

  /// The largest whole-number scale that fits a box.
  ///
  /// Whole numbers only. A fraction would put some source pixels across two
  /// destination ones and leave the strokes uneven, which is exactly what a
  /// bitmap is here to avoid.
  @MainActor func image(fitting box: CGSize, transparentRock: Bool = false) -> NSImage? {
    if let image = lixImage(fitting: box) { return image }
    if let image = resourceTileImage(fitting: box) { return image }
    let size = pixelSize
    guard size.width > 0, size.height > 0 else { return nil }
    let steps = min(Int(box.width) / size.width, Int(box.height) / size.height)
    return image(scale: steps, transparentRock: transparentRock)
  }

  @MainActor private static var cache: [String: NSImage] = [:]

  /// Keep control silhouettes white over the original 1-bit rock.
  @MainActor func monochromeImage(fitting box: CGSize) -> NSImage? {
    if let image = lixImage(fitting: box) { return image }
    if let image = resourceTileImage(fitting: box) { return image }
    let steps = max(1, art.scale(fitting: box))
    let key = "\(GameArtworkResources.revision)-mono-\(rawValue)-\(steps)"
    if let hit = Self.cache[key] { return hit }
    let width = rows.first?.count ?? 0, height = rows.count
    guard width > 0 else { return nil }
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    for (y, row) in rows.enumerated() { for (x, mark) in row.enumerated() {
      guard let colour = palette[mark] else { continue }
      if isOriginalTile && self != .rock && "9abcde".contains(mark) { continue }
      let p = (y * width + x) * 4
      let white = self == .pause || !isOriginalTile
      pixels[p..<p + 4] = [white ? 255 : colour.0, white ? 255 : colour.1, white ? 255 : colour.2, 255]
    } }
    let rgba = ClassicMacScene.monochromeRGBA(Data(pixels), width: width)
    guard let provider = CGDataProvider(data: rgba as CFData),
      let bitmap = CGImage(width: width, height: height, bitsPerComponent: 8,
        bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
    let image = NSImage(cgImage: bitmap, size: CGSize(width: pixelSize.width * steps, height: height * steps))
    Self.cache[key] = image
    return image
  }

  /**
   * Recreates the panel art at Macintosh scale without changing its logical size.
   */
  @MainActor func macImage(fitting box: CGSize, transparentRock: Bool = false) -> NSImage? {
    if let image = lixImage(fitting: box) { return image }
    if let image = resourceTileImage(fitting: box) { return image }
    let size = pixelSize
    guard size.width > 0, size.height > 0 else { return nil }
    let steps = min(Int(box.width) / size.width, Int(box.height) / size.height)
    guard steps >= 1 else { return nil }
    let key = "\(GameArtworkResources.revision)-mac-\(rawValue)-\(steps)-\(transparentRock)-\(SequelMacArtwork.revision)"
    if let hit = Self.cache[key] { return hit }
    guard let first = rows.first else { return nil }
    let width = first.count, height = rows.count
    var source = [UInt8](repeating: 0, count: width * height * 4)
    for (y, row) in rows.enumerated() {
      for (x, symbol) in row.enumerated() {
        guard let colour = art.colour(for: symbol, transparentRock: transparentRock) else { continue }
        let offset = (y * width + x) * 4
        source[offset..<offset + 4] = [colour.0, colour.1, colour.2, 255]
      }
    }
    let highWidth = size.width * 2, highHeight = size.height * 2
    var high = [UInt8](repeating: 0, count: highWidth * highHeight * 4)
    if isOriginalTile {
      guard let frame = try? SequelMacFrame(width: width, height: height, rgba: source),
            let recreated = try? SequelMacArtwork.reconstruct(frame,
              category: .architectural) else { return image(scale: steps, transparentRock: transparentRock) }
      for y in 0..<highHeight { for x in 0..<highWidth {
        let from = (y * recreated.width + x * 2) * 4
        let to = (y * highWidth + x) * 4
        high[to..<to + 4] = recreated.rgba[from..<from + 4]
      } }
    } else {
      guard let (red, green, blue) = palette["#"] else { return nil }
      let mask = GameStoneArt.doubleSilhouette(stride(from: 3, to: source.count, by: 4).map { source[$0] > 0 },
        width: width, height: height)
      let body = [red, green, blue, 255]
      let light = body.prefix(3).map { UInt8(clamping: Int($0) + max(12, (255 - Int($0)) / 5)) } + [255]
      let shade = body.prefix(3).map { UInt8(clamping: Int($0) - max(12, Int($0) / 4)) } + [255]
      for y in 0..<highHeight { for x in 0..<highWidth {
        let index = y * highWidth + x
        guard mask[index] else { continue }
        let leadingEdge = y == 0 || x == 0 || !mask[index - highWidth] || !mask[index - 1]
        let trailingEdge = y == highHeight - 1 || x == highWidth - 1 || !mask[index + highWidth] || !mask[index + 1]
        high[(index * 4)..<(index * 4 + 4)] = leadingEdge ? light[...] : trailingEdge ? shade[...] : body[...]
      } }
    }
    let bitmapWidth = highWidth * steps, bitmapHeight = highHeight * steps
    var pixels = [UInt8](repeating: 0, count: bitmapWidth * bitmapHeight * 4)
    for y in 0..<bitmapHeight { for x in 0..<bitmapWidth {
      let from = ((y / steps) * highWidth + x / steps) * 4
      let to = (y * bitmapWidth + x) * 4
      pixels[to..<to + 4] = high[from..<from + 4]
    } }
    guard let provider = CGDataProvider(data: Data(pixels) as CFData),
          let bitmap = CGImage(width: bitmapWidth, height: bitmapHeight,
            bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bitmapWidth * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false,
            intent: .defaultIntent) else { return nil }
    let result = NSImage(cgImage: bitmap,
      size: CGSize(width: size.width * steps, height: size.height * steps))
    Self.cache[key] = result
    return result
  }

  /// Renders the glyph at a whole-number scale.
  ///
  /// Results are kept, because the bar redraws every frame and the scale only
  /// changes when the window does.
  @MainActor func image(scale: Int, transparentRock: Bool = false) -> NSImage? {
    if let image = art.resourceTileImage(scale: scale) {
      return NSImage(cgImage: image, size: CGSize(width: image.width / 2, height: image.height))
    }
    if let image = lixImage(fitting: CGSize(width: pixelSize.width * max(1, scale), height: pixelSize.height * max(1, scale))) { return image }
    let steps = max(1, scale)
    let key = "\(GameArtworkResources.revision)-\(rawValue)-\(steps)-\(transparentRock)"
    if let hit = Self.cache[key] { return hit }

    let rows = self.rows
    guard let first = rows.first, !first.isEmpty else { return nil }
    let width = first.count * steps
    let height = rows.count * steps
    var pixels = [UInt8](repeating: 0, count: width * height * 4)

    for (row, line) in rows.enumerated() {
      for (column, mark) in line.enumerated() {
        guard let colour = art.colour(for: mark, transparentRock: transparentRock) else { continue }
        for dy in 0..<steps {
          for dx in 0..<steps {
            let offset = ((row * steps + dy) * width + column * steps + dx) * 4
            pixels[offset] = colour.0
            pixels[offset + 1] = colour.1
            pixels[offset + 2] = colour.2
            pixels[offset + 3] = 255
          }
        }
      }
    }

    guard let provider = CGDataProvider(data: Data(pixels) as CFData),
      // Interpolation off: the bar is scaled by whole numbers, and a smoothed
      // edge here would not match the sprites drawn beside it.
      let cgImage = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    else { return nil }

    let image = NSImage(cgImage: cgImage, size: CGSize(width: width / (isOriginalTile ? 2 : 1), height: height))
    Self.cache[key] = image
    return image
  }

  @MainActor private func resourceTileImage(fitting box: CGSize) -> NSImage? {
    let steps = art.scale(fitting: box)
    guard steps > 0, let image = art.resourceTileImage(scale: steps) else { return nil }
    return NSImage(cgImage: image, size: CGSize(width: image.width / 2, height: image.height))
  }

  @MainActor private func lixImage(fitting box: CGSize) -> NSImage? {
    guard GameArtworkSkin.usesLixInterface, let control = lixControl,
          let frame = GameArtworkResources.lixInterface?.control(control),
          let image = GameLixInterfaceArt.iconImage(frame) else { return nil }
    let fit = min(box.width / CGFloat(image.width), box.height / CGFloat(image.height))
    guard fit > 0 else { return nil }
    let scale = fit >= 0.5 ? floor(fit * 2) / 2 : fit
    return NSImage(cgImage: image, size: CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale))
  }

  private var lixControl: LixInterfaceArtwork.Control? {
    switch self {
    case .pause: .pause
    case .play: .play
    case .nuke: .nuke
    case .undo: .undo
    case .fastForward: .fastForward
    case .rewind: .rewind
    case .stepBackward: .stepBackward
    case .stepForward: .stepForward
    default: nil
    }
  }

  @MainActor func drawHUDIcon(in frame: CGRect, monochrome: Bool, enabled: Bool = true, selected: Bool = false,
                             macNukeImage: NSImage? = nil) {
    let limit: CGFloat = switch self {
    case .nuke: 88
    case .undo: 44
    default: 24
    }
    let side = max(0, min(limit, frame.width - 8, frame.height - 8))
    let box = CGSize(width: side, height: side)
    if GameArtworkSkin.usesLixInterface, let control = lixControl,
       let context = NSGraphicsContext.current?.cgContext,
       GameLixInterfaceArt.drawControl(control,
         in: CGRect(x: frame.midX - side / 2, y: frame.midY - side / 2, width: side, height: side),
         context: context, selected: selected, enabled: enabled) { return }
    let colourNuke = self == .nuke && !monochrome ? macNukeImage : nil
    guard let image = colourNuke ?? (monochrome ? monochromeImage(fitting: box) : macImage(fitting: box, transparentRock: true))
    else { return }
    let fit = min(1, side / max(image.size.width, image.size.height))
    let scale = colourNuke == nil ? 1 : floor(fit * 2) / 2
    guard scale > 0 else { return }
    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
    let x = floor((frame.midX - size.width / 2) * 2) / 2
    let y = floor((frame.midY - size.height / 2) * 2) / 2
    let icon = CGRect(origin: CGPoint(x: x, y: y), size: size)
    if !monochrome, let context = NSGraphicsContext.current?.cgContext,
       let bitmap = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
      context.saveGState()
      context.setAlpha(enabled ? 1 : 0.3)
      GameStoneArt.drawTextOutline(bitmap, in: icon, halo: true, context: context)
      context.restoreGState()
    }
    image.draw(in: icon, from: .zero,
      operation: .sourceOver, fraction: enabled ? 1 : 0.3,
      respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none.rawValue])
  }

  /// The glyph a button wears, or nil when the button carries wording instead.
  static func forButton(_ button: PanelButton, isPaused: Bool, canUndoNuke: Bool = false) -> PanelGlyph? {
    switch button {
    case .pause: return isPaused ? .play : .pause
    case .nuke: return canUndoNuke ? .undo : .nuke
    case .fastForward: return .fastForward
    case .rateDown, .rateUp, .skill: return nil
    }
  }
}

/// Shared speed control geometry for flat, CRT and sequel panels.
@MainActor enum SpeedPanelControls {
    static var help: String { L10n.text("Click speed to toggle. Hold to boost; release to return. Arrows apply the selected speed immediately.") }
    static func part(at point: CGPoint, in rect: CGRect) -> Int? { SpeedPanelArt.part(at: point, in: rect) }
    /// `bevelPixel` sets only the stone bevel. The contents keep their layout pixel, so a
    /// panel can match its neighbouring sockets without moving the label or arrows.
    static func draw(in rect: CGRect, label: String, active: Bool, bevelPixel: CGFloat? = nil,
        backdrop: NSImage? = nil, monochrome: Bool = false, drawBackground: (() -> Void)? = nil,
        textInset: CGFloat? = nil, arrows: Bool = true, flatDeck: Bool = false,
        interface: ClassicMacUserInterface? = nil) {
        let boxes = SpeedPanelArt.boxes(in: rect)
        let pixel = SpeedPanelArt.pixel(forHeight: rect.height)
        if let drawBackground { drawBackground() }
        else {
            GameStoneButton.draw(rect, selected: active, pixel: bevelPixel ?? pixel, backdrop: backdrop,
                monochrome: monochrome, playFace: .speed)
        }
        let area = (arrows ? boxes[1] : rect).insetBy(dx: textInset ?? pixel, dy: textInset ?? pixel)
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let labelBox = flatDeck ? area : SpeedPanelArt.multiplierBox(in: area, context: context, monochrome: monochrome)
        SpeedPanelArt.drawMultiplier(label, in: labelBox, interface: interface, monochrome: monochrome, context: context)
        if flatDeck {
            let height = max(0, min(15, area.height / 2 - 12))
            let top = min(area.midY + 20, area.maxY - height)
            let mark = CGRect(x: area.minX, y: top, width: area.width, height: height)
            SpeedPanelArt.drawForwardMark(centredIn: mark, in: context, monochrome: monochrome, halo: !monochrome)
        }
        if arrows {
            for (box, pointsRight) in [(boxes[0], false), (boxes[2], true)] {
                SpeedPanelArt.drawArrow(in: context, box: box, pointsRight: pointsRight,
                                        monochrome: monochrome, fineGrid: flatDeck)
            }
        }
    }
}

/// Flat information panels share the same pixel renderer on every platform.
@MainActor enum GameDisplayPanel {
  static func draw(_ frame: CGRect, pixel: CGFloat = 1) {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    GameDisplayArt.draw(in: context, frame: frame, pixel: pixel)
  }
}

/// Shared stone sockets for controls added beside the original panel artwork.
@MainActor enum GameStoneButton {
  /// The recessed area inside the bevel, where a glyph belongs.
  static func well(_ frame: CGRect, pixel: CGFloat) -> CGRect {
    GameStoneArt.well(frame, pixel: pixel)
  }

  /// Draws an original panel tile at the scale that fills the whole button, cropped to the
  /// well. The tile keeps its size, and its textured edge gives way to the stone bevel.
  /// A button wider than the tile repeats it side by side.
  static func drawTile(_ image: NSImage, in frame: CGRect, pixel: CGFloat) {
    guard let context = NSGraphicsContext.current?.cgContext,
      let bitmap = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
    GameStoneArt.drawTile(in: context, image: bitmap, logicalSize: image.size, frame: frame, pixel: pixel)
  }

  /// `backdrop` replaces the flat well colour, for example with panel rock.
  static func draw(_ frame: CGRect, selected: Bool, pixel: CGFloat, backdrop: NSImage? = nil, monochrome: Bool = false,
                   invertedBackdrop: Bool = false, playFace: GamePlayButtonArt.Face? = nil) {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    if !monochrome, let playFace, backdrop == nil, !invertedBackdrop {
      GamePlayButtonArt.draw(in: context, frame: frame, selected: selected, pixel: pixel, face: playFace)
      return
    }
    GameStoneArt.drawSocket(in: context, frame: frame, selected: selected, pixel: pixel, monochrome: monochrome)
    if !monochrome, let playFace {
      GamePlayButtonArt.drawFace(in: context, frame: frame, selected: selected, pixel: pixel, face: playFace)
    }
    if let backdrop { drawTile(backdrop, in: frame, pixel: pixel) }
    if invertedBackdrop {
      context.saveGState()
      context.setBlendMode(.difference)
      context.setFillColor(CGColor(gray: 1, alpha: 1))
      context.fill(well(frame, pixel: pixel))
      context.restoreGState()
    }
    GameStoneArt.drawAccent(in: context, frame: frame, selected: selected, pixel: pixel, monochrome: monochrome)
  }
}
#endif
