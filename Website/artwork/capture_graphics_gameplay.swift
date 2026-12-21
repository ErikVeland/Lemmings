// Offscreen graphics comparison capture. See Website/README.md for inputs and encoding.
import CoreGraphics
import Foundation
import ImageIO
import NxlvKit
import UniformTypeIdentifiers

let resources = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let levelURL = URL(fileURLWithPath: CommandLine.arguments[2])
let output = URL(fileURLWithPath: CommandLine.arguments[3], isDirectory: true)
let styles = resources.appendingPathComponent("NeoLemmix/styles")
let art = NeoLemmixMacArtwork(resources: resources)
let classic = try ClassicMainDATAssets.load(from: resources.appendingPathComponent("Ports/lemmings_dos_1991-07-30"))
let sprites = try NeoLemmixSpritePixels(stylesRootURL: styles, themeStyle: "orig_dirt", macArtwork: art.lemmings, classicAssets: classic)

func bitmap(_ width: Int, _ height: Int, _ bytes: [UInt8]) -> CGImage {
  CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
    bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
    provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil,
    shouldInterpolate: false, intent: .defaultIntent)!
}

func write(_ image: CGImage, _ name: String) {
  let url = output.appendingPathComponent(name + ".png")
  let dst = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(dst, image, nil)
  precondition(CGImageDestinationFinalize(dst))
}

let level = NxlvLevel(text: try String(contentsOf: levelURL, encoding: .utf8))!
let resolution = NxlvStyleResolver(stylesRootURL: styles).resolve(level: level)
let original = NxlvRenderer(retainsVisualLayers: true)
  .render(level: level, resolution: resolution).renderedLevel!
let enhanced = NxlvRenderer(retainsVisualLayers: true, macArtwork: art, highResolution: true)
  .render(level: level, resolution: resolution).renderedLevel!
precondition(original.width == enhanced.width && original.height == enhanced.height)
precondition(original.solidMask == enhanced.solidMask)
precondition(enhanced.macTerrainRGBA.count == original.width * original.height * 16)

var game = try NeoLemmixSimulation(level: level, renderedLevel: original)
var outfit = Set<Int>()
let colour = CGColorSpace(name: CGColorSpace.sRGB)!
let cellWidth = 600, cellHeight = 336
let width = original.width * 2, height = original.height * 2
var framesRendered = 0

func context(_ w: Int, _ h: Int) -> CGContext {
  let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
    space: colour, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  ctx.interpolationQuality = .none
  ctx.setFillColor(red: 0.023, green: 0.037, blue: 0.035, alpha: 1)
  ctx.fill(CGRect(x:0,y:0,width:w,height:h))
  return ctx
}

for tick in 0..<212 {
  for lem in game.lemmings where lem.canReceiveSkills && lem.action == .falling &&
      lem.position.y > 240 && outfit.count < 6 && !outfit.contains(lem.id) {
    if game.assign(skill: .floater, to: lem.id).wasAssigned { outfit.insert(lem.id) }
  }
  _ = game.tick()
  if tick < 72 { continue }
  let snapshot = game.snapshot()
  let actors = NeoLemmixRenderOrder.sorted(game.lemmings, selectedID: nil, highlightedID: nil).filter(\.isActive)
  let atlas = context(cellWidth * 2, cellHeight)
  for (offset, map, spriteSource) in [(0, original, NeoLemmixArtwork.Source.standard),
                                      (cellWidth, enhanced, NeoLemmixArtwork.Source.macintosh)] {
    let useMac = spriteSource == .macintosh
    let scale = useMac ? 2 : 1
    let scene = NeoLemmixSceneFrame.rgba(map, terrain: game.terrain, zones: game.configuration.zones,
      disabledZoneIDs: snapshot.disabledZoneIDs, gadgetAnimationFrames: snapshot.gadgetAnimationFrames,
      secondaryAnimationStates: snapshot.secondaryAnimationStates, tickCount: snapshot.tickCount,
      entranceOpenTick: game.configuration.entranceOpenTick, splitterDirections: snapshot.splitterDirections,
      useMacArtwork: useMac, useNeoLemmixHR: useMac)
    precondition(scene.count == (original.width * scale) * (original.height * scale) * 4)
    let ctx = context(width, height)
    ctx.draw(bitmap(original.width * scale,original.height * scale,scene),in:CGRect(x:0,y:0,width:width,height:height))
    for lem in actors {
      guard let f = sprites.frame(action: lem.action, direction: lem.direction, animationFrame: lem.animationFrame,
        traits: lem.traits, source: spriteSource, backpacks: useMac) else { continue }
      let fscale = 2 / f.pixelScale
      let x = lem.position.x * 2 - f.footX * fscale
      let y = lem.position.y * 2 - f.footY * fscale
      ctx.draw(f.image,in:CGRect(x:x,y:height-y-f.height*fscale,width:f.width*fscale,height:f.height*fscale))
    }
    let crop = CGRect(x:0,y:300,width:cellWidth,height:cellHeight)
    atlas.draw(ctx.makeImage()!.cropping(to:crop)!, in: CGRect(x:offset,y:0,width:cellWidth,height:cellHeight))
  }
  write(atlas.makeImage()!, String(format:"atlas-%03d",tick-72))
  framesRendered += 1
}
precondition(framesRendered == 140)
print("One simulation: \(framesRendered) paired ticks; \(outfit.count) assigned Floaters; matching collision masks.")
