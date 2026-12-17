import Foundation
import CryptoKit
import NxlvKit

func require(_ value: @autoclosure () -> Bool, _ message: String) throws {
    if !value() { throw SequelDataError.invalid(message) }
}
func rejects(_ operation: () throws -> Void) throws {
    do { try operation() } catch { return }
    throw SequelDataError.invalid("Invalid artwork was accepted.")
}
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let out = root.appendingPathComponent(".build/sequel-mac-artwork/complete")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
var inventory: [[String: Any]] = []
var categories: [String: Int] = [:]
var modified: [String: Int] = [:]
var cached = Set<String>()
func read(_ base: URL, _ path: String) throws -> Data { try Data(contentsOf: base.appendingPathComponent(path)) }
func digest(_ bytes: [UInt8]) -> String { SHA256.hash(data: Data(bytes)).map { String(format:"%02x",$0) }.joined() }
func frame(_ f: Lemmings2SpriteFrame, _ palette: [UInt8]) throws -> SequelMacFrame {
    try .init(width:f.width,height:f.height,x:f.x,y:f.y,pixels:f.pixels,palette:palette,opaque:f.opaque)
}
func frame(_ f: SequelIndexedImage, transparent: UInt8? = nil) throws -> SequelMacFrame {
    try .init(width:f.width,height:f.height,pixels:f.pixels,palette:f.palette,
              opaque: transparent.map { t in f.pixels.map { $0 != t } })
}
@MainActor @discardableResult func check(_ name: String, _ source: SequelMacFrame,
                                       _ category: SequelMacCategory, store: Bool = true) throws -> SequelMacFrame {
    let before = digest(source.rgba)
    let result = try SequelMacArtwork.reconstruct(source, category:category)
    try require(result.width == source.width*2 && result.height == source.height*2,"Wrong dimensions: \(name)")
    try require(result.x == source.x*2 && result.y == source.y*2,"Wrong origin: \(name)")
    try require(before == digest(source.rgba),"Source mutated: \(name)")
    var changed = false
    for y in 0..<result.height { for x in 0..<result.width {
        let s = ((y/2)*source.width+x/2)*4, d = (y*result.width+x)*4
        if result.rgba[d+3] != source.rgba[s+3] {
            let sourceX = x / 2, sourceY = y / 2
            let liquidTail = category == .liquid && source.rgba[s+3] == 0
                && (0..<sourceY).contains { source.rgba[($0 * source.width + sourceX) * 4 + 3] == 255 }
            try require(liquidTail && result.rgba[d+3] == 255,"Opacity changed: \(name)")
        }
        if result.rgba[d+3] == 0 {
            try require(result.rgba[d] == 0 && result.rgba[d+1] == 0 && result.rgba[d+2] == 0,"Transparent colour halo: \(name)")
        } else if result.rgba[d..<d+3] != source.rgba[s..<s+3] { changed = true }
    } }
    let hash = digest(result.rgba)
    if inventory.count % 197 == 0 {
        let repeated = try SequelMacArtwork.reconstruct(source,category:category)
        try require(repeated == result,"Nondeterministic reconstruction")
    }
    if store && cached.insert(hash).inserted {
        let path = out.appendingPathComponent(hash+".rgba")
        if !FileManager.default.fileExists(atPath:path.path) { try Data(result.rgba).write(to:path,options:.atomic) }
    }
    categories[category.rawValue,default:0] += 1
    if changed { modified[category.rawValue,default:0] += 1 }
    inventory.append(["asset":name,"category":category.rawValue,"width":result.width,"height":result.height,
        "x":result.x,"y":result.y,"sourceSHA256":before,"outputSHA256":hash,"changed":changed,"cached":store])
    return result
}

// Binary alpha, opaque black, odd dimensions and signed origins are independent.
let small = try SequelMacFrame(width:3,height:1,x:-7,y:3,
    rgba:[0,0,0,255, 255,0,255,0, 200,180,160,255])
let doubled = try check("synthetic-registration",small,.organic)
try require(doubled.width == 6 && doubled.height == 2 && doubled.x == -14 && doubled.y == 6,"Odd frame registration")
let liquidSource = try SequelMacFrame(width: 3, height: 4, rgba: [
    0,0,0,0, 0,0,0,0, 0,0,0,0,
    0,0,0,0, 24,112,184,255, 0,0,0,0,
    0,0,0,0, 0,0,0,0, 0,0,0,0,
    0,0,0,0, 0,0,0,0, 0,0,0,0
])
let liquid = try SequelMacArtwork.reconstruct(liquidSource, category: .liquid)
try require(liquid.rgba[(4 * liquid.width + 2) * 4 + 3] == 255,
            "Liquid body did not fill below an existing column")
try require(liquid.rgba[(4 * liquid.width + 0) * 4 + 3] == 0,
            "Liquid body filled an empty column")
try rejects { _ = try SequelMacFrame(width:1,height:1,rgba:[0,0,0,127]) }
try rejects { _ = try SequelMacFrame(width:1,height:1,x:Int.min,rgba:[0,0,0,255]) }
try rejects { _ = try SequelMacArtwork.reconstruct(small,category:.organic,edits:[.init(x:2,y:0,red:1,green:2,blue:3)]) }
try rejects { _ = try SequelMacArtwork.reconstruct(small,category:.organic,edits:[.init(x:6,y:0,red:1,green:2,blue:3)]) }

let l2 = root.appendingPathComponent("Sources/Ports/Lemm2")
let l3 = root.appendingPathComponent("Sources/Ports/LEM3CD")
let bank = try Lemmings2Sprites(data:read(l2,"VLEMMS.DAT"))
let intern = try Lemmings2SpecialGraphics(data:read(l2,"INTERN.DAT"))
let walker = try Lemmings2Walker(data:read(l2,"WALKER.DAT"))
let front = try Lemmings2FrontEnd(root:l2)
let masks = try Lemmings2TerrainMasks(root:l2)

func rgb(_ frame: SequelMacFrame, _ pixel: Int) -> Int {
    let p = pixel * 4
    return Int(frame.rgba[p]) << 16 | Int(frame.rgba[p+1]) << 8 | Int(frame.rgba[p+2])
}

// Compare eye positions at the same animation phase across all twelve palettes.
var classicEyes = [String: [Int]]()
@MainActor func checkActor(_ sprite: Lemmings2SpriteFrame, palette: [UInt8], tribe: Int,
                           animation: String, phase: Int) throws -> SequelMacFrame {
    let key = "\(animation)/\(phase)"
    let name = "l2/tribe\(tribe)/\(key)"
    let source = try frame(sprite, palette)
    let result = try check(name, source, animation == "walker" ? .lemmings2Walker : .lemmings2Actor)
    var eyes = [Int]()
    for p in 0..<(result.width * result.height) where result.rgba[p * 4 + 3] != 0 {
        let cell = p / result.width / 2 * source.width + p % result.width / 2
        let index = sprite.pixels[cell]
        if rgb(result, p) == 0x660011 {
            try require(index == 3, "L2 pupil left the skin in \(name).")
            eyes.append(p)
        }
        if index == 2 || index >= 4 {
            try require(rgb(result, p) == rgb(source, cell), "L2 hair or equipment changed colour in \(name).")
        }
    }
    if tribe == 0 { classicEyes[key] = eyes }
    try require(eyes == classicEyes[key], "L2 eye positions differ from Classic in \(name).")

    // Each stroke has six face-down frames. The Shimmier keeps looking ahead
    // while the hands pass in front of the hair. The hang-glider has one pose per side.
    if animation == "LM0C" && (6...11).contains(phase % 16) {
        try require(eyes.isEmpty, "L2 Swimmer has an eye above the water in \(name).")
    } else if let half = ["LM0C": 16, "LM2C": 25, "LM32": 1, "walker": 8][animation] {
        try require(eyes.count == 1 && eyes[0] % 2 == (phase < half ? 1 : 0),
                    "L2 pupil is missing or faces backwards in \(name).")
    }
    return result
}

var styles: [Lemmings2Style] = []
for (tribe,name) in Lemmings2Campaign.styleNames.enumerated() {
    let style = try Lemmings2Style(data:read(l2,"STYLES/\(name).DAT"))
    styles.append(style)
    let category = SequelMacCategory.lemmings2Terrain(tribe:tribe)
    for (i,pixels) in style.tiles.enumerated() {
        try check("l2/\(name)/tile/\(i)",.init(width:16,height:8,pixels:pixels,palette:style.palette),category)
    }
    let index = Array(try style.container.requiredSection("L2BI"))
    for i in 0..<(Int(index[0]) | Int(index[1])<<8) {
        let liquid = style.objects.contains { $0.type == 6 && $0.components.contains { $0.graphics == i && $0.graphicsFlags & 0x20 == 0 } }
        for (f,pixels) in try style.animation(i).enumerated() {
            try check("l2/\(name)/object/\(i)/\(f)",frame(pixels,transparent:0),liquid ? .liquid : .mechanical)
        }
    }
    let special = try Lemmings2SpecialGraphics(data:read(l2,"STYLES/\(name).DAT"))
    for i in 0..<(try special.animationCount) {
        for (f,pixels) in try special.animation(i).enumerated() {
            try check("l2/\(name)/special/\(i)/\(f)",frame(pixels,style.palette),.mechanical)
        }
    }
    for (name,frames) in bank.animations.sorted(by:{$0.key<$1.key}) {
        for (i,f) in frames.enumerated() {
            _ = try checkActor(f, palette: style.palette, tribe: tribe, animation: name, phase: i)
        }
    }
    for (i,f) in walker.frames.enumerated() {
        let upgraded = try checkActor(f, palette: style.palette, tribe: tribe, animation: "walker", phase: i)
        let colours = Set(stride(from: 0, to: upgraded.rgba.count, by: 4)
            .filter { upgraded.rgba[$0+3] != 0 }
            .map { Array(upgraded.rgba[$0..<$0+3]) })
        try require(colours.contains([255,170,34]) && colours.contains([102,0,17]) && colours.contains([255,255,255]),
                    "Walker lacks Macintosh face, eye or cuffs: \(name), frame \(i)")
        try require(colours.contains(Array(style.palette[8..<11])), "Walker lost its tribe hair colour: \(name), frame \(i)")
    }
    for i in 0..<(try intern.animationCount) {
        for (f,pixels) in try intern.animation(i).enumerated() {
            try check("l2/tribe\(tribe)/intern/\(i)/\(f)",frame(pixels,style.palette),.mechanical)
        }
    }
    print("PASS L2 \(name): tiles, objects, lemmings, walker and effects")
}
for (name,bank) in front.banks.sorted(by:{$0.key<$1.key}) {
    for (p,palette) in bank.palettes.enumerated() {
        for (a,frames) in bank.sprites.enumerated() {
            for (f,image) in frames.enumerated() {
                try check("l2/frontend/\(name)/\(p)/\(a)/\(f)",frame(image,palette),.architectural)
            }
        }
    }
}
let uiPalette = Lemmings2Panel.palette(over:styles[0].palette)
for (name,pixels) in front.pictures.sorted(by:{$0.key<$1.key}) {
    try check("l2/screen/\(name)",.init(width:320,height:200,pixels:pixels,palette:front.banks["MENU"]!.palettes[0]),.architectural)
}
for (name,frames) in [("skill",front.panel.skills),("control",front.panel.controls)] {
    for (i,f) in frames.enumerated() { try check("l2/panel/\(name)/\(i)",frame(f,uiPalette),.architectural) }
}
for (i,glyph) in front.font.glyphs.enumerated() {
    try check("l2/font/\(i)",.init(width:16,height:11,pixels:glyph,palette:uiPalette,opaque:glyph.map{$0 != 0}),.architectural)
}

var levelCount = 0
for number in Array(0..<120)+[904,906,908,910] {
    let level = try Lemmings2Level(data:read(l2,String(format:"LEVELS/LEVEL%03d.DAT",number)))
    let style = styles[level.style]
    let terrain = try Lemmings2Terrain(level:level,style:style)
    let renderedTerrain = try check("l2/level/\(number)",frame(terrain.image),.lemmings2Terrain(tribe:level.style),store:false)
    if number == 20, let changed = terrain.image.pixels.firstIndex(where:{$0 != 0}) {
        var pixels = terrain.image.pixels; pixels[changed] = 0
        let edited = try SequelMacArtwork.reconstruct(.init(width:terrain.image.width,height:terrain.image.height,
            pixels:pixels,palette:terrain.image.palette),category:.organic)
        let cx = changed % terrain.image.width, cy = changed / terrain.image.width
        for y in 0..<edited.height { for x in 0..<edited.width
            where abs(x/2-cx)>1 || abs(y/2-cy)>1 {
            let p = (y*edited.width+x)*4
            try require(edited.rgba[p..<p+4] == renderedTerrain.rgba[p..<p+4],"Terrain detail changed outside the edit neighbourhood")
        } }
    }
    // A rendered frame cannot mutate the engine or its 1x terrain masks.
    var game = try Lemmings2Runtime(level:level,style:style,masks:masks,
        practiceSkills:number >= 900 ? [.jumper,.runner,.builder,.basher,.digger,.climber,.floater,.roper] : nil)
    var control = game
    for _ in 0..<30 {
        game.step(); control.step()
        if game.tick % 10 == 0 {
            _ = try SequelMacArtwork.reconstruct(.init(width:game.configuration.width,height:game.configuration.height,
                pixels:game.pixels,palette:game.configuration.palette),category:.lemmings2Terrain(tribe:level.style))
        }
    }
    try require(game.pixels == control.pixels && game.solid == control.solid && game.tick == control.tick,
        "Rendering altered L2 gameplay")
    levelCount += 1
}
for styleNumber in 1...3 {
    let style = try Lemmings3Style(directory:l3.appendingPathComponent("STYLES"),number:styleNumber)
    for (name,bank) in [("perm",style.permanent),("temp",style.temporary)] {
        for o in bank.objects.values.sorted(by:{$0.identifier<$1.identifier}) where o.columns>0 && o.rows>0 {
            for f in 0..<o.frameCount {
                let image = try bank.image(object:o.identifier,frame:f,palette:style.palette)
                try check("l3/\(styleNumber)/\(name)/\(o.identifier)/\(f)",frame(image,transparent:255),
                          o.flags == 0x4001 ? .liquid : o.frameCount>1 ? .mechanical : .lemmings3Terrain(style:styleNumber))
            }
        }
    }
    for number in ((styleNumber-1)*100+1)...((styleNumber-1)*100+30) {
        let level = try Lemmings3Level(data:read(l3,String(format:"LEVELS/LEVEL%03d.DAT",number)))
        let perm = try Lemmings3Objects(data:read(l3,String(format:"LEVELS/PERM%03d.OBS",level.permanentObjectsReference)))
        let temp = try Lemmings3Objects(data:read(l3,String(format:"LEVELS/TEMP%03d.OBS",level.temporaryObjectsReference)))
        let scene = try Lemmings3Scene(level:level,style:style,permanent:perm,temporary:temp)
        try check("l3/level/\(number)",frame(scene.image),.lemmings3Terrain(style:styleNumber),store:false)
        var game = try Lemmings3Runtime(level:level,style:style,permanent:perm,temporary:temp)
        var control = game
        for _ in 0..<30 { game.step(); control.step() }
        _ = try SequelMacArtwork.reconstruct(frame(scene.image),category:.lemmings3Terrain(style:styleNumber))
        try require(game.terrainEdits == control.terrainEdits && game.tick == control.tick && game.saved == control.saved,
            "Rendering altered L3 gameplay")
        levelCount += 1
    }
    print("PASS L3 style \(styleNumber): both object banks and 30 levels")
}
func checkChroniclesActions(_ bank: Lemmings3Sprites) throws {
    let fixture = try Lemmings3Runtime(configuration: .init(
        width: 64, height: 48, attributes: Array(repeating: 0x1000, count: 64 * 48),
        entrance: .init(x: 8, y: 8), exits: [.init(x: 48, y: 32)], extras: [.init(x: 16, y: 30, direction: 1)]))
    var actor = fixture.lemmings[0]
    func sample(_ state: Lemmings3Runtime.State, _ age: Int, _ bankID: Int, _ expected: Int,
                dx: Int = 0, dy: Int = 0) throws {
        actor.state = state
        actor.age = age
        let before = actor
        let pose = Lemmings3ActorPose.select(actor) { bank.animations.indices.contains($0) ? bank.animations[$0].frames.count : 0 }
        try require(pose?.animation == bankID && pose?.frame == expected && pose?.offsetX == dx && pose?.offsetY == dy,
                    "Wrong Chronicles pose for \(state) at age \(age), direction \(actor.direction).")
        try require(actor == before, "Choosing the Chronicles pose changed the actor.")
    }
    for side in 0...1 {
        actor.direction = side == 0 ? 1 : -1
        try sample(.walking, 19, side, 3)
        try sample(.falling, 32, 3, 8 + side * 5)
        try sample(.blocking, 4, 11, 4 + side * 6)
        try sample(.blocking, 6, 12, 0)
        try sample(.floating, 10, 41 + side, 9)
        try sample(.floating, 11, 41 + side, 8)
        try sample(.climbing, 13, 36 + side * 3, 9, dx: -2 * actor.direction)
        try sample(.jumping, 5, 16 + side, 5)
        actor.mobilityTool = .shimmy
        try sample(.jumping, 5, 60 + side * 2, 5)
        try sample(.shimmying, 1, 61 + side * 2, 4, dy: 2)
        actor.mobilityTool = nil
        try sample(.building, 7, 18 + side, 2)
        actor.workDirection = .up
        try sample(.building, 12, 23, 12)
        try sample(.digging, 2, 24 + side, 8)
        actor.workDirection = .down
        try sample(.digging, 2, 24 + side, 6)
        try sample(.digging, 4, 26 + side, 5)
        actor.workDirection = side == 0 ? .right : .left
        try sample(.digging, 4, 28 + side, 3)
        try sample(.exiting, 8, 32 + side, 17)
        try sample(.swimming, 5, 47 + side, 4, dy: 10)
        try sample(.drowning, 8, 54, 5, dy: 7)
        try sample(.drowning, 69, 55, 14, dy: 7)
        actor.state = .swimming
        let fallback = Lemmings3ActorPose.select(actor) { $0 == side ? 16 : 0 }
        try require(fallback?.animation == side && fallback?.offsetY == 0, "Missing strip kept a swimming offset.")
        try require(Lemmings3ActorPose.select(actor) { _ in 0 } == nil, "An empty bank selected a frame.")
    }
}
let graphics = l3.appendingPathComponent("GRAPHICS")
for url in try FileManager.default.contentsOfDirectory(at:graphics,includingPropertiesForKeys:nil).sorted(by:{$0.path<$1.path}) where url.pathExtension == "IND" {
    let prefix = url.deletingPathExtension().lastPathComponent
    let sprites = try Lemmings3Sprites(index:read(graphics,prefix+".IND"),commands:read(graphics,prefix+".CMP"))
    if prefix.hasPrefix("TRIBE") { try checkChroniclesActions(sprites) }
    let base = try Lemmings3Style(directory:l3.appendingPathComponent("STYLES"),number:1).palette
    let palette = try Lemmings3Sprites.palette(read(graphics,prefix+".PAL"),over:base)
    for (a,animation) in sprites.animations.enumerated() {
        let actor = prefix.hasPrefix("TRIBE") && a < 90
        for (f,image) in animation.frames.enumerated() {
            let name = "l3/\(prefix)/\(a)/\(f)"
            let source = try SequelMacFrame(width: animation.width, height: animation.height,
                                            pixels: image.pixels, palette: palette, opaque: image.opaque)
            let result = try check(name, source, actor ? .lemmings3Actor : .mechanical)
            guard prefix.hasPrefix("TRIBE") else { continue }
            if actor {
                // Shadow already uses the dark pupil colour elsewhere. Only the new
                // highlight identifies the eye. The other tribes use a distinct pupil.
                let shadow = prefix == "TRIBE010"
                var foundEye = false
                for p in 0..<(result.width * result.height) where rgb(result, p) == (shadow ? 0xc8eeff : 0x660011) {
                    let cell = p / result.width / 2 * source.width + p % result.width / 2
                    let index = image.pixels[cell]
                    try require(shadow ? index == 15 : index == 1 || index == 2,
                                "L3 eye moved outside its original dark pixel in \(name).")
                    foundEye = true
                }
                if a == 0 || a == 1 { try require(foundEye, "L3 Walker lost the eye in \(name).") }
            } else if a == 91 || a == 92 {
                let inks = Set((0..<(source.width * source.height)).map { rgb(source, $0) })
                try require((0..<(result.width * result.height)).allSatisfy { inks.contains(rgb(result, $0)) },
                            "L3 direction arrow acquired a new colour in \(name).")
            }
        }
    }
}
try require(levelCount == 214,"Incomplete level coverage")
for category in [SequelMacCategory.lemmings2Actor, .lemmings3Actor, .organic] {
    try require((modified[category.rawValue] ?? 0) > 100, "Too few \(category.rawValue) frames have 2× detail.")
}
let report: [String: Any] = ["revision":SequelMacArtwork.revision,"levels":levelCount,
    "frames":inventory.count,"uniqueCachedFrames":cached.count,"categories":categories,"modifiedFrames":modified,"assets":inventory]
try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("manifest.json"),options:.atomic)
let goldenPath = root.appendingPathComponent("Tests/SequelMacArtworkTests/goldens.json")
if CommandLine.arguments.contains("--record-goldens") {
    let prefixes = ["l2/CLASSIC/tile/", "l2/CAVEMAN/tile/", "l2/EGYPTIAN/tile/", "l2/OUTDOOR/tile/",
        "l2/tribe0/walker/", "l2/tribe0/LM05/", "l2/tribe0/LM19/", "l2/tribe0/LM26/",
        "l2/CLASSIC/object/", "l2/BEACH/object/", "l2/frontend/MENU/", "l2/panel/skill/",
        "l3/TRIBE004/", "l3/TRIBE005/", "l3/TRIBE010/", "l3/CREAT000/", "l3/1/perm/", "l3/2/temp/", "l3/3/perm/"]
        + (1..<12).map { "l2/tribe\($0)/walker/" }
    let selected = prefixes.flatMap { prefix in inventory.filter { ($0["asset"] as! String).hasPrefix(prefix) }.prefix(4) }
    try JSONSerialization.data(withJSONObject:selected,options:[.prettyPrinted,.sortedKeys]).write(to:goldenPath,options:.atomic)
} else {
    let expected = try JSONSerialization.jsonObject(with:Data(contentsOf:goldenPath)) as! [[String:Any]]
    let actual = Dictionary(uniqueKeysWithValues:inventory.map { ($0["asset"] as! String,$0) })
    for record in expected {
        let name = record["asset"] as! String
        guard let current = actual[name] else { throw SequelDataError.invalid("Missing artwork golden: \(name)") }
        for key in ["sourceSHA256","outputSHA256"] {
            try require(current[key] as? String == record[key] as? String,"Artwork golden changed: \(name), \(key)")
        }
    }
    print("PASS \(expected.count) checked-in visual hashes")
}
print("PASS \(inventory.count) frames, \(cached.count) generated cache entries, \(levelCount) levels")
