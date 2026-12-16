import Foundation
import NxlvKit

func require(_ value: Bool, _ message: String) throws {
    if !value { throw SequelDataError.invalid(message) }
}

// Advance an independent copy. The caller can still interrupt the action on the same tick.
func checkPose(_ start: Lemmings3Runtime, _ strip: Int, _ frame: Int? = nil,
               after ticks: Int = 0, offsetY: Int = 0) throws {
    var game = start
    for _ in 0..<ticks { game.step() }
    guard let actor = game.lemmings.first else {
        throw SequelDataError.invalid("Missing L3 actor at tick \(game.tick).")
    }
    let pose = Lemmings3ActorPose.select(actor, in: game) { _ in 64 }
    let sample = frame.map { " frame \($0)" } ?? ""
    try require(pose?.animation == strip && (frame == nil || pose?.frame == frame) && pose?.offsetY == offsetY,
        "Expected L3 strip \(strip)\(sample) at y offset \(offsetY) on tick \(game.tick). Got \(String(describing: pose)).")
}

func checkVictim(_ start: Lemmings3Runtime, trap: Lemmings3Runtime.Trap, bank: Lemmings3Sprites) throws {
    let left = start.lemmings[0].direction < 0
    let side = left ? 1 : 0
    // Check the first and last visible samples separately from the object's rearm tick.
    let expected: (ticks: Int, first: Int, startFrame: Int, last: Int, endFrame: Int)
    switch trap.subtype {
    case 2, 4: expected = (3, 11, side * 6, 11, side * 6 + 2)
    case 3: expected = (11, 84 + side, 0, 84 + side, 10)
    case 5: expected = (27, 86 + side * 2, 1, 87 + side * 2, 11)
    case 6: expected = (11, 84 + side, 0, 84 + side, 11)
    case 7: expected = (24, 80 + side * 2, 0, 81 + side * 2, 5)
    case 8: expected = left ? (8, 85, 0, 85, 7) : (12, 0, 0, 84, 10)
    case 9: expected = (28, 80 + side * 2, 0, 83, 4)
    case 10: expected = (20, 86 + side * 2, 0, 87 + side * 2, 3)
    default: throw SequelDataError.invalid("Missing L3 victim fixture for trap \(trap.id).")
    }
    try require(expected.ticks <= trap.cycleTicks, "L3 trap \(trap.id) cut short its victim sequence.")
    let row = trap.cells.filter { $0.y == 46 }.map(\.x)
    guard let farX = left ? row.min() : row.max() else {
        throw SequelDataError.invalid("Missing L3 trap row for \(trap.id).")
    }
    var game = start
    for tick in 0..<trap.cycleTicks {
        let actor = game.lemmings[0]
        try require(actor.state == .trapped, "L3 trap \(trap.id) released its victim early.")
        let pose = Lemmings3ActorPose.select(actor, in: game) { strip in
            bank.animations.indices.contains(strip) ? bank.animations[strip].frames.count : 0
        }
        if tick < expected.ticks {
            guard let pose, bank.animations.indices.contains(pose.animation),
                  bank.animations[pose.animation].frames.indices.contains(pose.frame) else {
                throw SequelDataError.invalid("Missing L3 victim pose in trap \(trap.id) at tick \(tick).")
            }
            if tick == 0 {
                try require(pose.animation == expected.first && pose.frame == expected.startFrame,
                            "Wrong L3 capture pose for trap \(trap.id).")
                let firstX: Int
                switch trap.subtype {
                case 8: firstX = left ? 6 : 1
                case 9: firstX = left ? 2 : 6
                default: firstX = left ? 8 : 0
                }
                try require(actor.x + pose.offsetX == farX + firstX && actor.y + pose.offsetY == 48,
                            "Wrong L3 capture position for trap \(trap.id).")
            }
            if tick == expected.ticks - 1 {
                try require(pose.animation == expected.last && pose.frame == expected.endFrame,
                            "Wrong final L3 victim pose for trap \(trap.id).")
            }
        } else {
            try require(pose == nil, "The L3 victim reappeared before trap \(trap.id) rearmed.")
        }
        game.step()
    }
    try require(game.lemmings[0].state == .dead &&
                Lemmings3ActorPose.select(game.lemmings[0], in: game) { _ in 64 } == nil,
                "The L3 victim remained visible after trap \(trap.id) rearmed.")
}

do {
    try require(Lemmings3Runtime.Tool(sourceIdentifier: 5003) == .hadoken &&
                Lemmings3Runtime.Tool.hadoken.sourceIdentifier == 5003 &&
                Lemmings3Runtime.Tool.hadoken.initialQuantity == 1,
                "L3 source object 5003 is a one-use Hadoken")
    try require(Lemmings3Runtime.Tool(sourceIdentifier: 5006) == .shimmy &&
                Lemmings3Runtime.Tool.shimmy.sourceIdentifier == 5006 &&
                Lemmings3Runtime.Tool.shimmy.initialQuantity == 8,
                "L3 source object 5006 is an eight-use Shimmy")
    try require(Lemmings3Runtime.Tool(sourceIdentifier: 5002) == .spade &&
                Lemmings3Runtime.Tool.spade.initialQuantity == 8,
                "L3 source object 5002 is an eight-use Spade")
    try require(Lemmings3Runtime.Tool(sourceIdentifier: 5007) == .clock &&
                Lemmings3Runtime.Tool.clock.sourceIdentifier == 5007,
                "L3 source object 5007 is a time clock")
    try require(Lemmings3Runtime.Tool(sourceIdentifier: 5009) == .grenade &&
                Lemmings3Runtime.Tool.grenade.sourceIdentifier == 5009 &&
                Lemmings3Runtime.Tool.grenade.initialQuantity == 4,
                "L3 source object 5009 is a four-grenade box")
    let record = Data([7, 0, 32, 0, 0, 0, 2, 0, 1, 1, 1, 0, 0, 0, 0])
    let sequential = try Lemmings3StyleBank(objects: record, frames: Data([0, 0, 1, 1, 0, 0, 16]), blocks: Data())
    try require(try sequential.attributes(object: 7) == [0x1000], "L3 sequential native attribute words")
    let sparse = try Lemmings3StyleBank(objects: record, frames: Data([0, 0, 0, 1, 0, 7, 0, 0, 0, 96, 0]), blocks: Data())
    try require(try sparse.attributes(object: 7) == [0x60], "L3 sparse native attribute words")
    let malformed = try Lemmings3StyleBank(objects: record, frames: Data([0, 0, 0, 1, 0, 7, 0, 1, 0, 96, 0]), blocks: Data())
    var rejected = false
    do { _ = try malformed.attributes(object: 7) } catch { rejected = true }
    try require(rejected, "L3 rejects out-of-range attribute cells")
    print("PASS native L3 attribute grids and bounds")
    let basePalette = [UInt8](repeating: 17, count: 1024)
    let spritePalette = try Lemmings3Sprites.palette(Data(repeating: 255, count: 96), over: basePalette)
    try require(spritePalette.prefix(128).allSatisfy { $0 == 255 } && Array(spritePalette.dropFirst(128)) == Array(basePalette.dropFirst(128)), "L3 creature palette masks VGA bits and preserves terrain colors")
    var badPaletteRejected = false
    do { _ = try Lemmings3Sprites.palette(Data(repeating: 0, count: 95), over: basePalette) }
    catch { badPaletteRejected = true }
    try require(badPaletteRejected, "L3 truncated creature palette rejected")
    var tags = [UInt16](repeating: 0x1000, count: 128 * 64)
    for y in 48..<64 { for x in 0..<128 { tags[y * 128 + x] = 0x20 } }
    let config = Lemmings3Runtime.Configuration(width: 128, height: 64, attributes: tags,
        entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)], total: 1, releaseInterval: 1, releaseDelay: 0)
    var game = try Lemmings3Runtime(configuration: config)
    for _ in 0..<20 { game.step() }
    try require(game.lemmings[0].state == .walking, "L3 landing")
    try require(game.assign(.blocker, to: 0), "L3 blocker assignment")
    let blockedX = game.lemmings[0].x
    for _ in 0..<10 { game.step() }
    try require(game.lemmings[0].x == blockedX, "L3 blocker holds position")
    try require(!game.assign(.blocker, to: 0), "L3 duplicate blocker rejected")
    try require(game.assign(.walker, to: 0) && game.lemmings[0].direction == 1, "L3 unblock")
    try checkPose(game, 14, 0)
    try checkPose(game, 14, 5, after: 5)
    try checkPose(game, 0, after: 6)
    try require(game.assign(.walker, to: 0) && game.lemmings[0].direction == -1, "L3 turn")
    try checkPose(game, 2, 0)
    try checkPose(game, 2, 6, after: 6)
    try checkPose(game, 1, 0, after: 7)
    try checkPose(game, 1, 8, after: 8)
    try require(game.assign(.walker, to: 0), "L3 turn back")
    try checkPose(game, 2, 7)
    try require(game.assign(.jumper, to: 0), "L3 jump")
    try checkPose(game, 16, 0)
    game.step()
    try require(game.lemmings[0].y < 48, "L3 jump rises")
    for _ in 0..<150 { game.step() }
    try require(game.saved == 1 && game.isComplete, "L3 jump, landing and exit")
    var replay = try Lemmings3Runtime(configuration: config)
    var duplicate = replay
    for _ in 0..<200 { replay.step(); duplicate.step() }
    try require(replay.lemmings == duplicate.lemmings, "L3 deterministic replay")
    try require(!replay.assign(.walker, to: 0), "L3 completed run rejects actions")
    var aborted = try Lemmings3Runtime(configuration: config)
    aborted.step(); aborted.abort()
    let abortedTick = aborted.tick
    aborted.step()
    try require(aborted.isComplete && aborted.lost == 1 && aborted.tick == abortedTick, "L3 abort is terminal")
    print("PASS experimental L3 landing, blocker, turn, jump, exit and deterministic ticks")

    var ledgePickup = try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: tags,
        entrance: .init(x: 100, y: 40), exits: [.init(x: 110, y: 46)], total: 1,
        releaseInterval: 1000, releaseDelay: 1000, pickups: [.init(id: 0, tool: .shimmy, x: 20, y: 48)],
        extras: [.init(x: 20, y: 47, direction: 1)]))
    ledgePickup.step()
    try require(ledgePickup.lemmings[0].tool == nil && ledgePickup.lemmings[0].y == 48,
        "L3 does not collect a tool before landing on its top cell")
    ledgePickup.step()
    try require(ledgePickup.lemmings[0].tool == .shimmy && ledgePickup.lemmings[0].quantity == 8 &&
                ledgePickup.pickups[0].quantity == 0,
        "L3 collects the full tool stock at an exact ledge contact")
    try checkPose(ledgePickup, 18, 0)
    try checkPose(ledgePickup, 18, 14, after: 14)
    try checkPose(ledgePickup, 0, 4, after: 15)
    try require(ledgePickup.assign(.drop, to: 0), "L3 pickup did not allow an immediate drop.")
    try checkPose(ledgePickup, 18, 14)
    try require(!ledgePickup.assign(.drop, to: 0), "L3 accepted a drop with empty hands.")
    try checkPose(ledgePickup, 18, 0, after: 14)
    try checkPose(ledgePickup, 18, 16, after: 15)
    try checkPose(ledgePickup, 0, after: 16)
    print("PASS L3 landing on the top pickup cell")

    var softTags = tags
    for x in 24..<32 { softTags[48 * 128 + x] = 0x2020 }
    var worn = try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: softTags,
        entrance: .init(x: 100, y: 40), exits: [.init(x: 110, y: 46)], total: 1,
        releaseInterval: 1000, releaseDelay: 1000, extras: [.init(x: 24, y: 48, direction: 1)]))
    worn.step()
    try require(worn.lemmings[0].state == .walking && worn.attributes[48 * 128 + 24] == 0x2020,
        "L3 landing leaves source soft terrain intact")
    worn.step()
    try require(worn.lemmings[0].x == 25 && worn.attributes[48 * 128 + 24] == 0x1000 &&
                worn.attributes[48 * 128 + 25] == 0x2020 && worn.terrainEdits[48 * 128 + 24] == false,
        "L3 walking wears the departed source soft-terrain foot pixel")
    worn.step()
    try require(worn.attributes[48 * 128 + 25] == 0x1000 && worn.terrainEdits[48 * 128 + 25] == false,
        "L3 walking wear follows successive foot positions")
    print("PASS L3 source soft terrain wears under walking feet")
    var wornBoxTags = softTags
    for y in 49..<56 { wornBoxTags[y * 128 + 24] = 0x1000 }
    var wornPickup = Lemmings3Runtime.Pickup(id: 0, tool: .bricks, x: 24, y: 40)
    wornPickup.ignoredBy = 0
    var wornBox = try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: wornBoxTags,
        entrance: .init(x: 100, y: 40), exits: [.init(x: 110, y: 46)], total: 1,
        releaseInterval: 1000, releaseDelay: 1000, pickups: [wornPickup],
        extras: [.init(x: 24, y: 48, direction: 1)]))
    wornBox.step(); wornBox.step()
    try require(wornBox.pickups[0].y == 40 && wornBox.attributes[48 * 128 + 24] == 0x1000,
                "L3 original box stays while support first wears")
    wornBox.step()
    try require(wornBox.pickups[0].y == 42,
                "L3 original box falls after its source support wears")

    func riseGame(direction: Int, blockedAhead: Bool = false) throws -> Lemmings3Runtime {
        var terrain = [UInt16](repeating: 0x1000, count: 128 * 64)
        for y in 48..<64 { for x in 0..<128 { terrain[y * 128 + x] = 0x20 } }
        let wallX = 20 + direction
        for y in 42..<48 { terrain[y * 128 + wallX] = 0x20 }
        if blockedAhead { terrain[34 * 128 + wallX + direction * 8] = 0x20 }
        var run = try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: terrain,
            entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)],
            total: 1, releaseInterval: 1, releaseDelay: 0))
        for _ in 0..<6 { run.step() }
        if direction < 0 { try require(run.assign(.walker, to: 0), "L3 faces the left rise") }
        run.step()
        return run
    }
    for direction in [-1, 1] {
        let risen = try riseGame(direction: direction)
        try require(risen.lemmings[0].x == 20 + direction && risen.lemmings[0].y == 42,
            "L3 crosses a six-pixel rise in either direction")
    }
    let blockedRise = try riseGame(direction: 1, blockedAhead: true)
    try require(blockedRise.lemmings[0].x == 20 && blockedRise.lemmings[0].direction == -1,
        "L3 checks projected clearance before a high rise")
    var alignedTags = tags
    for y in 42..<48 { for x in 24..<32 { alignedTags[y * 128 + x] = 0x20 } }
    var alignedRise = try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: alignedTags,
        entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)], total: 1,
        releaseInterval: 1, releaseDelay: 0))
    for _ in 0..<10 { alignedRise.step() }
    try require(alignedRise.lemmings[0].x == 24 && alignedRise.lemmings[0].y == 42,
        "L3 crosses a six-pixel rise at the leading block edge")
    var eightTags = tags
    for y in 40..<48 { for x in 24..<128 { eightTags[y * 128 + x] = 0x20 } }
    var eightRise = try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: eightTags,
        entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)], total: 1,
        releaseInterval: 1, releaseDelay: 0))
    for _ in 0..<10 { eightRise.step() }
    try require(eightRise.lemmings[0].x == 24 && eightRise.lemmings[0].y == 40,
        "L3 crosses a continuous eight-pixel rise at the leading block edge")
    for y in 40..<48 { for x in 32..<128 { eightTags[y * 128 + x] = 0x1000 } }
    var thinRise = try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: eightTags,
        entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)], total: 1,
        releaseInterval: 1, releaseDelay: 0))
    for _ in 0..<10 { thinRise.step() }
    try require(thinRise.lemmings[0].x == 23 && thinRise.lemmings[0].direction == -1,
        "L3 turns at a thin eight-pixel shelf")
    print("PASS L3 directional high rise and projected clearance")

    func leftClassRise(projected: UInt16) throws -> Lemmings3Runtime {
        let width = 64, height = 64
        var terrain = [UInt16](repeating: 0x1000, count: width * height)
        for y in 48..<height { for x in 0..<width { terrain[y * width + x] = 0x20 } }
        for y in 40..<48 { terrain[y * width + 23] = 0x0060 }
        terrain[40 * width + 15] = projected
        var run = try Lemmings3Runtime(configuration: .init(width: width, height: height, attributes: terrain,
            entrance: .init(x: 50, y: 40), exits: [.init(x: 55, y: 40)], total: 1,
            releaseInterval: 1000, releaseDelay: 1000, extras: [.init(x: 24, y: 48, direction: -1)]))
        run.step()
        run.step()
        return run
    }
    for projected: UInt16 in [0x0060, 0x2020] {
        let run = try leftClassRise(projected: projected)
        try require(run.lemmings[0].x == 23 && run.lemmings[0].y == 40 && run.lemmings[0].direction == -1,
            "L3 leftward source stair rises at phase seven with one projected class or source brick cell")
    }
    let plainProjection = try leftClassRise(projected: 0x0020)
    try require(plainProjection.lemmings[0].x == 24 && plainProjection.lemmings[0].direction == 1,
        "L3 leftward source stair still turns without a qualifying projected cell")
    print("PASS L3 leftward source stair rise")

    var trapTags = tags
    for y in 46..<48 { for x in 40..<56 { trapTags[y * 128 + x] = 0x4000 } }
    let trap = Lemmings3Runtime.Trap(id: 0, cells: [.init(x: 40, y: 46), .init(x: 48, y: 46)], frameCount: 12)
    for invalid in [
        Lemmings3Runtime.Trap(id: 0, cells: trap.cells, frameCount: 12, startFrame: 12),
        Lemmings3Runtime.Trap(id: 0, cells: trap.cells, frameCount: 12, frameDelay: -1),
        Lemmings3Runtime.Trap(id: 0, cells: trap.cells, frameCount: 12, cyclePause: 128)
    ] {
        var rejected = false
        do {
            _ = try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: trapTags,
                entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)], traps: [invalid]))
        } catch { rejected = true }
        try require(rejected, "L3 rejects invalid trap animation bounds")
    }
    func trapGame(total: Int = 1, interval: Int = 1, covered: Bool = false) throws -> Lemmings3Runtime {
        try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: covered ? tags : trapTags,
            entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)], total: total,
            releaseInterval: interval, releaseDelay: 0, traps: [trap]))
    }
    var victim = try trapGame()
    for _ in 0..<30 { victim.step() }
    try require(victim.lemmings[0].state == .trapped && victim.trapFrame(id: 0) > 0, "L3 native trap cell triggers animation")
    try require(!victim.assign(.jumper, to: 0), "L3 trapped lemmings reject actions")
    for _ in 0..<150 { victim.step() }
    try require(victim.lost == 1 && victim.isComplete && victim.trapFrame(id: 0) == 0, "L3 trap finishes and rearms")
    var crowd = try trapGame(total: 2)
    for _ in 0..<200 { crowd.step() }
    try require(crowd.lost == 1 && crowd.saved == 1, "L3 trap takes one victim per cycle")
    var rearmed = try trapGame(total: 2, interval: 60)
    for _ in 0..<300 { rearmed.step() }
    try require(rearmed.lost == 2, "L3 trap captures again after rearming")
    var covered = try trapGame(covered: true)
    for _ in 0..<200 { covered.step() }
    try require(covered.saved == 1, "L3 covered trap trigger is inactive")
    var jumper = try trapGame()
    for _ in 0..<200 {
        for lem in jumper.lemmings where lem.state == .walking && lem.x == 36 { _ = jumper.assign(.jumper, to: lem.id) }
        jumper.step()
    }
    try require(jumper.saved == 1, "L3 jumping clears a trap trigger")
    print("PASS L3 trap bounds, capture, animation, cooldown, covering and jumping")

    var climbTags = [UInt16](repeating: 0x1000, count: 128 * 128)
    for y in 96..<128 { for x in 0..<128 { climbTags[y * 128 + x] = 0x20 } }
    for y in 48..<96 { for x in 48..<128 { climbTags[y * 128 + x] = 0x20 } }
    var climber = try Lemmings3Runtime(configuration: .init(width: 128, height: 128, attributes: climbTags,
        entrance: .init(x: 20, y: 88), exits: [.init(x: 110, y: 46)], total: 1, releaseInterval: 1, releaseDelay: 0,
        pickups: (0..<4).map { .init(id: $0, tool: .sucker, x: 20, y: 88) }))
    for _ in 0..<12 { climber.step() }
    try require(climber.lemmings[0].quantity == 32, "L3 stacked Sucker pickups grant eight charges each")
    try require(climber.useTool(to: 0, direction: .up), "L3 activates suckers")
    try require(climber.lemmings[0].quantity == 32 && climber.lemmings[0].mobilityTool == .sucker, "L3 Sucker stock remains until climbing")
    var sawClimbing = false
    for _ in 0..<250 { climber.step(); sawClimbing = sawClimbing || climber.lemmings[0].state == .climbing }
    try require(sawClimbing && climber.saved == 1 && climber.lemmings[0].quantity > 0, "L3 climbs a wall past five seconds and keeps unused charges")
    var ledgeTags = [UInt16](repeating: 0x1000, count: 128 * 128)
    for y in 96..<128 { for x in 0..<128 { ledgeTags[y * 128 + x] = 0x20 } }
    for y in 56..<96 { for x in 48..<128 { ledgeTags[y * 128 + x] = 0x20 } }
    var ledge = try Lemmings3Runtime(configuration: .init(width: 128, height: 128, attributes: ledgeTags,
        entrance: .init(x: 20, y: 88), exits: [.init(x: 110, y: 54)], total: 1, releaseInterval: 1, releaseDelay: 0,
        pickups: [.init(id: 0, tool: .sucker, x: 20, y: 88)]))
    for _ in 0..<12 { ledge.step() }
    try require(ledge.useTool(to: 0, direction: .right), "L3 activates Sucker before the 40-pixel wall")
    for _ in 0..<250 {
        let previous = ledge.lemmings[0]
        ledge.step()
        if previous.state == .climbing && ledge.lemmings[0].state == .walking {
            try checkPose(ledge, 36, 0, offsetY: previous.y - ledge.lemmings[0].y)
            try checkPose(ledge, 37, 14, after: 15)
            try checkPose(ledge, 0, after: 16)
        }
    }
    try require(ledge.saved == 1 && ledge.lemmings[0].quantity == 1, "L3 Sucker steps onto a 40-pixel ledge with one pickup")
    var shimmyTags = [UInt16](repeating: 0x1000, count: 128 * 128)
    for y in 96..<128 { for x in 0..<128 where x < 36 || x >= 92 { shimmyTags[y * 128 + x] = 0x20 } }
    for x in 20..<100 { shimmyTags[64 * 128 + x] = 0x20 }
    func shimmyGame() throws -> Lemmings3Runtime {
        try Lemmings3Runtime(configuration: .init(width: 128, height: 128, attributes: shimmyTags,
            entrance: .init(x: 20, y: 88), exits: [.init(x: 110, y: 94)], total: 1, releaseInterval: 1, releaseDelay: 0,
            pickups: [.init(id: 0, tool: .shimmy, x: 20, y: 88),
                      .init(id: 1, tool: .shimmy, x: 20, y: 88)]))
    }
    var shimmier = try shimmyGame()
    for _ in 0..<12 { shimmier.step() }
    try require(shimmier.useTool(to: 0, direction: .right), "L3 activates shimmy jump")
    var sawShimmying = false
    for _ in 0..<250 { shimmier.step(); sawShimmying = sawShimmying || shimmier.lemmings[0].state == .shimmying }
    try require(sawShimmying && shimmier.saved == 1, "L3 crosses a gap along a flat ceiling")
    var stockTags = [UInt16](repeating: 0x1000, count: 256 * 96)
    for x in 0..<256 { stockTags[64 * 256 + x] = 0x2020; stockTags[48 * 256 + x] = 0x2020 }
    func shimmyDistance(stock: Int) throws -> Int {
        var run = try Lemmings3Runtime(configuration: .init(width: 256, height: 96, attributes: stockTags,
            entrance: .init(x: 32, y: 64), exits: [.init(x: 240, y: 64)], total: 1, releaseDelay: 1,
            pickups: [.init(id: 0, tool: .shimmy, x: 32, y: 56, quantity: stock)]))
        run.step()
        try require(run.lemmings[0].quantity == stock && run.useTool(to: 0, direction: .right),
                    "L3 Shimmy pickup supplies the expected stock")
        var distance = 0
        var grabbed = false
        for _ in 0..<300 {
            let before = run.lemmings[0]
            run.step()
            let actor = run.lemmings[0]
            grabbed = grabbed || actor.state == .shimmying
            if before.state == .shimmying {
                distance += actor.x - before.x
                if distance > 0 && distance.isMultiple(of: 8) {
                    try require(actor.quantity == stock - distance / 8,
                                "L3 Shimmy spends one stock per eight hanging steps")
                }
                if actor.state == .falling { break }
            }
        }
        try require(grabbed && distance == stock * 8 && run.lemmings[0].quantity == 0 &&
                    run.lemmings[0].tool == nil && run.lemmings[0].mobilityTool == nil,
                    "L3 Shimmy releases when its stock is exhausted")
        return distance
    }
    let oneShimmyPickup = try shimmyDistance(stock: 8)
    let twoShimmyPickups = try shimmyDistance(stock: 16)
    try require(oneShimmyPickup == 64 && twoShimmyPickups == 128,
                "L3 Shimmy distance scales with pickup stock")
    var ceilingTags = stockTags
    ceilingTags[47 * 256 + 48] = 0x2020
    ceilingTags[48 * 256 + 52] = 0x20
    var ceilingWear = try Lemmings3Runtime(configuration: .init(width: 256, height: 96, attributes: ceilingTags,
        entrance: .init(x: 32, y: 64), exits: [.init(x: 240, y: 64)], total: 1, releaseDelay: 1,
        pickups: [.init(id: 0, tool: .shimmy, x: 32, y: 56),
                  .init(id: 1, tool: .bricks, x: 48, y: 40)]))
    ceilingWear.step()
    try require(ceilingWear.useTool(to: 0, direction: .right), "L3 activates Shimmy below source dirt")
    for _ in 0..<100 where ceilingWear.lemmings[0].x < 56 { ceilingWear.step() }
    try require(ceilingWear.lemmings[0].state == .shimmying &&
                ceilingWear.attributes[47 * 256 + 48] == 0x1000 &&
                ceilingWear.attributes[48 * 256 + 48] == 0x1000 &&
                ceilingWear.terrainEdits[47 * 256 + 48] == false &&
                ceilingWear.terrainEdits[48 * 256 + 48] == false &&
                ceilingWear.attributes[48 * 256 + 52] == 0x20 &&
                ceilingWear.pickups[1].y == 40,
                "L3 Shimmy wears source ceiling behind the actor and preserves permanent terrain")
    ceilingWear.step()
    try require(ceilingWear.pickups[1].y == 42,
                "L3 placed Bricks fall after Shimmy removes their last support pixel")
    var interrupted = try shimmyGame()
    for _ in 0..<12 { interrupted.step() }
    _ = interrupted.useTool(to: 0, direction: .right)
    for _ in 0..<40 where interrupted.lemmings[0].state != .shimmying { interrupted.step() }
    try require(interrupted.assign(.walker, to: 0) && interrupted.lemmings[0].state == .falling && interrupted.lemmings[0].mobilityTool == nil, "L3 walker releases ceiling grip")
    shimmyTags[64 * 128 + 60] = 0x1000
    var uneven = try shimmyGame()
    for _ in 0..<12 { uneven.step() }
    _ = uneven.useTool(to: 0, direction: .right)
    for _ in 0..<200 { uneven.step() }
    try require(uneven.lost == 1, "L3 shimmy releases at an uneven ceiling")
    var tallWall = [UInt16](repeating: 0x1000, count: 128 * 512)
    for y in 480..<512 { for x in 0..<128 { tallWall[y * 128 + x] = 0x20 } }
    for y in 16..<480 { for x in 48..<128 { tallWall[y * 128 + x] = 0x20 } }
    var exhausted = try Lemmings3Runtime(configuration: .init(width: 128, height: 512, attributes: tallWall,
        entrance: .init(x: 20, y: 472), exits: [.init(x: 110, y: 14)], total: 1, releaseInterval: 1, releaseDelay: 0,
        pickups: [.init(id: 0, tool: .sucker, x: 20, y: 472)]))
    for _ in 0..<12 { exhausted.step() }
    _ = exhausted.useTool(to: 0, direction: .up)
    for _ in 0..<100 where exhausted.lemmings[0].state != .climbing { exhausted.step() }
    try require(exhausted.lemmings[0].state == .climbing, "L3 reaches a tall wall with Sucker equipped")
    let startingHeight = exhausted.lemmings[0].y
    for _ in 0..<150 where exhausted.lemmings[0].state == .climbing { exhausted.step() }
    try require(exhausted.lemmings[0].state == .falling && exhausted.lemmings[0].mobilityTool == nil &&
                exhausted.lemmings[0].quantity == 0 && startingHeight - exhausted.lemmings[0].y == 32,
                "L3 exhausts one Sucker pickup after 32 pixels of climb")
    print("PASS L3 sucker activation, wall climbing, shimmy jump, ceiling traversal and release")

    func explosiveGame(_ tool: Lemmings3Runtime.Tool, protected: Bool = false) throws -> Lemmings3Runtime {
        var run = try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: tags,
            entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)], total: 1, releaseInterval: 1, releaseDelay: 0,
            pickups: [.init(id: 0, tool: tool, x: 20, y: 40), .init(id: 1, tool: .bricks, x: 30, y: 40)],
            backgroundAttributes: protected ? tags : nil))
        for _ in 0..<12 { run.step() }
        return run
    }
    var bomber = try explosiveGame(.bomb)
    try require(bomber.useTool(to: 0, direction: .up), "L3 drops bomb at feet")
    try require(bomber.explosives.count == 1 && bomber.lemmings[0].tool == nil, "L3 bomb consumption")
    try checkPose(bomber, 0, 5)
    try checkPose(bomber, 20, 12, after: 1)
    try require(bomber.assign(.blocker, to: 0), "L3 bomber remains controllable after placement")
    try checkPose(bomber, 11, 0)
    for _ in 0..<114 { bomber.step() }
    try require(bomber.lost == 0 && bomber.terrainEdits.isEmpty, "L3 bomb waits five seconds")
    bomber.step()
    try require(bomber.lost == 1 && bomber.explosives.isEmpty && bomber.terrainEdits.values.contains(false), "L3 bomb blast kills and removes terrain")
    try require(bomber.pickups[1].quantity == 8, "L3 blast leaves tool boxes intact")
    var protectedBomb = try explosiveGame(.bomb, protected: true)
    _ = protectedBomb.useTool(to: 0, direction: .right); _ = protectedBomb.assign(.blocker, to: 0)
    for _ in 0..<115 { protectedBomb.step() }
    try require(protectedBomb.terrainEdits.isEmpty && protectedBomb.lost == 1, "L3 blast preserves permanent terrain")
    var grenadier = try explosiveGame(.grenade)
    let launchX = grenadier.lemmings[0].x
    try require(grenadier.useTool(to: 0, direction: .down), "L3 throws grenade in facing direction")
    try checkPose(grenadier, 45, 0)
    try checkPose(grenadier, 45, 12, after: 12)
    try checkPose(grenadier, 0, after: 13)
    try require(grenadier.lemmings[0].quantity == 3 && grenadier.explosives[0].velocityX == 4 && grenadier.explosives[0].velocityY == -4, "L3 four-grenade box and 45-degree launch")
    _ = grenadier.assign(.blocker, to: 0)
    for _ in 0..<183 { grenadier.step() }
    try require(grenadier.explosives.count == 1 && grenadier.explosives[0].x > launchX && grenadier.terrainEdits.isEmpty, "L3 grenade travels and waits eight seconds")
    grenadier.step()
    try require(grenadier.explosives.isEmpty && grenadier.terrainEdits.values.contains(false), "L3 grenade blast creates a crater")
    print("PASS L3 bomb and grenade inventory, fuses, terrain, permanent protection and tool-box survival")
    var fighter = try explosiveGame(.hadoken)
    try require(fighter.lemmings[0].tool == .hadoken && fighter.lemmings[0].quantity == 1, "L3 Hadoken box has one charge")
    let fireballX = fighter.lemmings[0].x
    try require(fighter.useTool(to: 0, direction: .left), "L3 Hadoken activation")
    try checkPose(fighter, 34, 0)
    try require(Lemmings3Runtime.Fireball.animation == 90 && fighter.fireballs.first?.animationFrame == 0,
                "L3 right-facing fireball must start at TRIBE strip 90, frame 0.")
    try require(fighter.lemmings[0].tool == nil && fighter.lemmings[0].quantity == 0 && fighter.fireballs.count == 1, "L3 Hadoken consumes one charge")
    fighter.step()
    try require(fighter.fireballs[0].x == fireballX + 4, "L3 Hadoken follows facing, not work direction")
    for _ in 0..<80 { fighter.step() }
    try require(fighter.fireballs.isEmpty && fighter.lost == 0 && fighter.terrainEdits.isEmpty, "L3 Hadoken does not harm lemmings or terrain")
    func creatureGame(_ kind: Lemmings3Runtime.Creature.Kind, tool: Lemmings3Runtime.Tool? = nil, total: Int = 2) throws -> Lemmings3Runtime {
        try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: tags,
            entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)], total: total, releaseInterval: 1, releaseDelay: 0,
            pickups: tool.map { [.init(id: 0, tool: $0, x: 20, y: 40)] } ?? [],
            creatures: [.init(id: 10, kind: kind, x: 70, y: kind == .buzzard ? 20 : 48, direction: -1)]))
    }
    var charmed = try creatureGame(.fatale)
    for _ in 0..<20 { charmed.step() }
    try require(charmed.lemmings.filter { $0.charmedBy != nil }.count == 1, "L3 Fatale charms one lemming at a time")
    let charmedID = charmed.lemmings.first { $0.charmedBy != nil }!.id
    try require(charmed.assign(.blocker, to: charmedID), "L3 blocker distracts a charmed lemming")
    try require(charmed.lemmings[charmedID].charmedBy == nil && charmed.lemmings[charmedID].charmImmunity == 46, "L3 distraction clears charm and grants recovery time")
    charmed.step()
    try require(charmed.lemmings.first { $0.charmedBy != nil }?.id != charmedID, "L3 Fatale cannot immediately reclaim a distracted lemming")
    var doomed = try creatureGame(.fatale, total: 1)
    for _ in 0..<200 { doomed.step() }
    try require(doomed.lost == 1 && doomed.isComplete && doomed.lemmings[0].charmedBy == nil && doomed.creatures[0].alive, "L3 uninterrupted charm is fatal")
    var defended = try creatureGame(.fatale, tool: .hadoken, total: 1)
    for _ in 0..<12 { defended.step() }
    try require(defended.useTool(to: 0, direction: .right), "L3 charmed carrier can fire a Hadoken")
    for _ in 0..<20 { defended.step() }
    try require(!defended.creatures[0].alive && defended.lost == 0 && defended.lemmings[0].charmedBy == nil, "L3 Hadoken defeats creature and clears attraction")
    var potato = try creatureGame(.potato, total: 20)
    var previousLosses = 0
    for _ in 0..<150 {
        potato.step()
        try require(potato.lost - previousLosses <= 1, "L3 creature attack does not kill a whole crowd at once")
        previousLosses = potato.lost
    }
    try require(potato.lost > 0 && potato.released > 10, "L3 Potato Beast attacks draw reserve replacements")
    var buzzard = try creatureGame(.buzzard, total: 1)
    var sameBuzzard = buzzard
    for _ in 0..<150 { buzzard.step(); sameBuzzard.step() }
    try require(buzzard.lost == 1 && buzzard.creatures == sameBuzzard.creatures && buzzard.lemmings == sameBuzzard.lemmings, "L3 Buzzard pursuit and combat are deterministic")
    var confinedTags = tags
    for y in 0..<48 { confinedTags[y * 128 + 12] = 0x20; confinedTags[y * 128 + 40] = 0x20 }
    var creatureBomb = try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: confinedTags,
        entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)], total: 1, releaseInterval: 1, releaseDelay: 0,
        pickups: [.init(id: 0, tool: .bomb, x: 20, y: 40)],
        creatures: [.init(id: 10, kind: .fatale, x: 24, y: 48), .init(id: 11, kind: .fatale, x: 32, y: 48, direction: -1)]))
    for _ in 0..<12 { creatureBomb.step() }
    try require(creatureBomb.useTool(to: 0, direction: .right) && creatureBomb.assign(.blocker, to: 0), "L3 drops bomb near creatures")
    for _ in 0..<115 { creatureBomb.step() }
    try require(creatureBomb.creatures.allSatisfy { !$0.alive }, "L3 explosion defeats creatures within its radius")
    print("PASS L3 Fatale charm, distraction, Hadoken combat, Potato attacks, reserves and Buzzard pursuit")
    var moleTags = tags
    for y in 28..<48 { for x in 50..<90 { moleTags[y * 128 + x] = 0x20 } }
    func moleGame(_ terrain: [UInt16], permanent: [UInt16]? = nil) throws -> Lemmings3Runtime {
        try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: terrain,
            entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)], total: 1, releaseInterval: 1, releaseDelay: 0,
            backgroundAttributes: permanent, creatures: [.init(id: 10, kind: .mole, x: 46, y: 48)]))
    }
    var mole = try moleGame(moleTags)
    for _ in 0..<12 { mole.step() }
    try require(mole.creatures[0].x < 50 && mole.terrainEdits.isEmpty && mole.lost == 0,
        "L3 Mole patrol turns at destructible terrain without excavating it")
    var taggedBrickTerrain = moleTags
    for y in 28..<48 { for x in 50..<90 { taggedBrickTerrain[y * 128 + x] = 0x2020 } }
    var steeredMole = try moleGame(taggedBrickTerrain)
    for _ in 0..<8 { steeredMole.step() }
    try require(steeredMole.creatures[0].direction == -1 && steeredMole.terrainEdits.isEmpty,
        "L3 Mole turns at static terrain with the brick tag without digging")
    var guidedTags = [UInt16](repeating: 0x1000, count: 128 * 64)
    for y in 48..<64 { for x in 0..<128 { guidedTags[y * 128 + x] = 0x20 } }
    var guidedMole = try Lemmings3Runtime(configuration: .init(width: 128, height: 64,
        attributes: guidedTags, entrance: .init(x: 16, y: 40), exits: [.init(x: 112, y: 46)],
        total: 1, releaseInterval: 1000, releaseDelay: 1000,
        pickups: [.init(id: 0, tool: .bricks, x: 80, y: 40)],
        extras: [.init(x: 80, y: 48, direction: 1)],
        creatures: [.init(id: 10, kind: .mole, x: 8, y: 48, direction: 1)]))
    for _ in 0..<4 { guidedMole.step() }
    try require(guidedMole.lemmings[0].tool == .bricks &&
                guidedMole.useTool(to: 0, direction: .up),
                "L3 Mole guide case collects and activates player-built bricks")
    var brickTriggeredTunnel = false
    for _ in 0..<160 {
        guidedMole.step()
        if guidedMole.creatures[0].digDirection.dy > 0 {
            brickTriggeredTunnel = true
            break
        }
    }
    try require(brickTriggeredTunnel && guidedMole.terrainEdits.values.contains(true),
        "L3 Mole starts a tunnel at player-built brick terrain and leaves the bricks intact")
    var stoneMole = try moleGame(moleTags, permanent: moleTags)
    for _ in 0..<32 { stoneMole.step() }
    try require(stoneMole.terrainEdits.isEmpty, "L3 mole preserves permanent terrain")
    var dropTerrain = Array(repeating: UInt16(0x1000), count: 320 * 200)
    for y in 192..<200 { for x in 0..<320 { dropTerrain[y * 320 + x] = 0x20 } }
    for y in 134..<152 { for x in 104..<112 { dropTerrain[y * 320 + x] = 0x20 } }
    var dropMole = Lemmings3Runtime.Creature(id: 0, kind: .mole, x: 120, y: 152)
    dropMole.digDirection = .downRight
    var dropGame = try Lemmings3Runtime(configuration: .init(width: 320, height: 200,
        attributes: dropTerrain, entrance: .init(x: 16, y: 40), exits: [.init(x: 300, y: 100)],
        total: 1, releaseInterval: 1000, releaseDelay: 1000, creatures: [dropMole]))
    for _ in 0..<6 { dropGame.step() }
    try require(dropGame.creatures[0].x == 112 && dropGame.creatures[0].y == 156 &&
        dropGame.creatures[0].digDirection == .down,
        "L3 Mole exits a diagonal tunnel into a vertical drop")
    for _ in 0..<9 { dropGame.step() }
    try require(dropGame.creatures[0].x == 112 && dropGame.creatures[0].y == 192 &&
        dropGame.creatures[0].digDirection == .right,
        "L3 Mole falls to the floor and resumes patrol")
    var patrolGround = Array(repeating: UInt16(0x1000), count: 128 * 64)
    for y in 48..<64 { for x in 0..<128 { patrolGround[y * 128 + x] = 0x20 } }
    var patrolMole = Lemmings3Runtime.Creature(id: 0, kind: .mole, x: 40, y: 48)
    patrolMole.age = 183
    var patrolGame = try Lemmings3Runtime(configuration: .init(width: 128, height: 64,
        attributes: patrolGround, entrance: .init(x: 16, y: 40), exits: [.init(x: 112, y: 46)],
        total: 1, releaseInterval: 1000, releaseDelay: 1000, creatures: [patrolMole]))
    for expectedX in [42, 43, 44] {
        patrolGame.step()
        try require(patrolGame.creatures[0].x == expectedX,
            "L3 Mole grounded patrol follows the source 2-1-1 pixel cadence")
    }
    var landingMole = Lemmings3Runtime.Creature(id: 0, kind: .mole, x: 40, y: 44)
    landingMole.digDirection = .down
    var landingGame = try Lemmings3Runtime(configuration: .init(width: 128, height: 64,
        attributes: patrolGround, entrance: .init(x: 16, y: 40), exits: [.init(x: 112, y: 46)],
        total: 1, releaseInterval: 1000, releaseDelay: 1000, creatures: [landingMole]))
    landingGame.step()
    landingGame.step()
    try require(landingGame.creatures[0].x == 42, "L3 Mole starts its source cadence after landing")
    var landingX = landingGame.creatures[0].x
    for step in [0, 1, 2, 1, 1, 1, 2, 4, 1, 1, 1, 1] {
        landingGame.step()
        landingX += step
        try require(landingGame.creatures[0].x == landingX,
            "L3 Mole post-landing cadence follows the source 12-tick movement pattern")
    }
    var towardWallTerrain = Array(repeating: UInt16(0x1000), count: 320 * 200)
    for y in 192..<200 { for x in 0..<320 { towardWallTerrain[y * 320 + x] = 0x20 } }
    for y in 134..<152 { for x in 104..<110 { towardWallTerrain[y * 320 + x] = 0x20 } }
    var towardWall = Lemmings3Runtime.Creature(id: 0, kind: .mole, x: 120, y: 152, direction: -1)
    towardWall.digDirection = .downLeft
    var wallGame = try Lemmings3Runtime(configuration: .init(width: 320, height: 200,
        attributes: towardWallTerrain, entrance: .init(x: 16, y: 40), exits: [.init(x: 300, y: 100)],
        total: 1, releaseInterval: 1000, releaseDelay: 1000, creatures: [towardWall]))
    wallGame.step()
    try require(wallGame.creatures[0].moleDropDelay == 0 && wallGame.creatures[0].digDirection == .downLeft,
        "L3 Mole keeps digging when it moves toward the remaining wall")
    var multipleHatches = try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: tags,
        entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)], total: 20, releaseInterval: 1, releaseDelay: 0,
        additionalEntrances: [.init(x: 70, y: 40)]))
    multipleHatches.step(); multipleHatches.step()
    try require(multipleHatches.lemmings.map(\.x) == [20, 70], "L3 rotates releases between native hatch positions")
    for _ in 0..<200 { multipleHatches.step() }
    try require(multipleHatches.saved == 10 && multipleHatches.reserve == 10 && multipleHatches.isComplete, "L3 multiple hatches share population and reserves")

    func toolGame(_ tool: Lemmings3Runtime.Tool, permanent: Bool = false) throws -> Lemmings3Runtime {
        var run = try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: tags,
            entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)], total: 1, releaseInterval: 1, releaseDelay: 0,
            pickups: [.init(id: 0, tool: tool, x: 20, y: 40)], backgroundAttributes: permanent ? tags : nil))
        for _ in 0..<12 { run.step() }
        return run
    }
    var leftStrike = try toolGame(.hadoken)
    try require(leftStrike.assign(.walker, to: 0) && leftStrike.useTool(to: 0, direction: .right),
                "L3 did not accept the palm strike after a turn.")
    try checkPose(leftStrike, 34, 4)
    try checkPose(leftStrike, 34, 7, after: 10)
    try checkPose(leftStrike, 1, after: 11)
    try require(leftStrike.fireballs.first?.animationFrame == 3, "L3 left-facing fireball must start at frame 3.")
    var builder = try toolGame(.bricks)
    try require(builder.lemmings[0].tool == .bricks && builder.lemmings[0].quantity == 8 && builder.pickups[0].quantity == 0, "L3 automatic pickup")
    try require(!builder.useTool(to: 0, direction: .down), "L3 rejects straight-down building")
    try require(builder.useTool(to: 0, direction: .upRight), "L3 direction selection")
    builder.step()
    try require(builder.lemmings[0].quantity == 7 && builder.terrainEdits.values.contains(true), "L3 building changes terrain and consumes one brick")
    try require(builder.assign(.walker, to: 0), "L3 interrupts building")
    try require(builder.assign(.drop, to: 0), "L3 drops remaining inventory")
    try require(builder.lemmings[0].tool == nil && builder.pickups.last?.quantity == 7, "L3 preserves quantity on drop")
    builder.step()
    try require(builder.lemmings[0].tool == nil, "L3 does not immediately reclaim its dropped box")
    var verticalTags = [UInt16](repeating: 0x1000, count: 64 * 64)
    for y in 48..<64 { for x in 0..<40 { verticalTags[y * 64 + x] = 0x20 } }
    for y in 24..<64 { for x in 40..<48 { verticalTags[y * 64 + x] = 0x20 } }
    var verticalBuilder = try Lemmings3Runtime(configuration: .init(width: 64, height: 64,
        attributes: verticalTags, entrance: .init(x: 8, y: 48), exits: [.init(x: 52, y: 46)],
        total: 1, releaseInterval: 1000, releaseDelay: 1000,
        pickups: [.init(id: 0, tool: .bricks, x: 32, y: 40)],
        extras: [.init(x: 39, y: 48, direction: 1)]))
    verticalBuilder.step()
    try checkPose(verticalBuilder, 20, 0)
    try require(verticalBuilder.lemmings[0].tool == .bricks &&
                verticalBuilder.useTool(to: 0, direction: .up),
                "L3 starts vertical Bricks beside an intact rock wall")
    verticalBuilder.step()
    try require(verticalBuilder.lemmings[0].y == 44 && verticalBuilder.lemmings[0].quantity == 7,
                "L3 vertical Bricks raise the actor four pixels per placement")
    for _ in 0..<16 { verticalBuilder.step() }
    let verticalCellsMatch = (40..<48).allSatisfy { y in
        (32..<40).allSatisfy { verticalBuilder.attributes[y * 64 + $0] == 0x2020 } &&
        (40..<48).allSatisfy { verticalBuilder.attributes[y * 64 + $0] == 0x20 }
    }
    try require(verticalBuilder.lemmings[0].x == 39 && verticalBuilder.lemmings[0].y == 40 &&
                verticalBuilder.lemmings[0].quantity == 6 && verticalCellsMatch,
                "L3 vertical Bricks align to eight-pixel cells without replacing adjacent rock")
    var dropTags = [UInt16](repeating: 0x1000, count: 128 * 64)
    for y in 48..<64 { for x in 0..<128 { dropTags[y * 128 + x] = 0x20 } }
    for y in 24..<32 { for x in 40..<64 { dropTags[y * 128 + x] = 0x20 } }
    var fallingBox = try Lemmings3Runtime(configuration: .init(width: 128, height: 64,
        attributes: dropTags, entrance: .init(x: 100, y: 40), exits: [.init(x: 110, y: 46)],
        total: 1, releaseInterval: 1000, releaseDelay: 1000,
        pickups: [.init(id: 0, tool: .sucker, x: 40, y: 16),
                  .init(id: 1, tool: .spade, x: 80, y: 16)],
        extras: [.init(x: 40, y: 24, direction: 1)]))
    fallingBox.step()
    try require(fallingBox.lemmings[0].tool == .sucker, "L3 ledge actor collects Sucker")
    try require(fallingBox.assign(.drop, to: 0), "L3 ledge actor drops Sucker")
    let droppedID = fallingBox.pickups.last!.id
    let droppedY = fallingBox.pickups.last!.y
    fallingBox.step()
    try require(fallingBox.pickups.last!.id == droppedID && fallingBox.pickups.last!.y == droppedY + 2,
                "L3 dropped Sucker falls from an open ledge")
    for _ in 0..<20 { fallingBox.step() }
    try require(fallingBox.pickups.last!.y == 40 && fallingBox.pickups[1].y == 16,
                "L3 dropped Sucker lands on lower terrain while source pickup remains fixed")
    var stair = try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: tags,
        entrance: .init(x: 100, y: 40), exits: [.init(x: 110, y: 46)], total: 2,
        releaseInterval: 1000, releaseDelay: 1000,
        pickups: [.init(id: 0, tool: .bricks, x: 32, y: 40)],
        extras: [.init(x: 40, y: 48, direction: -1), .init(x: 56, y: 48, direction: -1)]))
    for _ in 0..<3 { stair.step() }
    try require(stair.useTool(to: 0, direction: .upLeft), "L3 starts a constructed staircase")
    for _ in 0..<16 { stair.step() }
    try require(stair.lemmings[1].x == 38 && stair.lemmings[1].y == 48,
        "L3 follower reaches the first constructed step")
    stair.step()
    try require(stair.lemmings[1].x == 37 && stair.lemmings[1].y == 40,
        "L3 follower climbs an eight-pixel constructed step")
    for _ in 0..<8 { stair.step() }
    try require(stair.lemmings[1].x == 29 && stair.lemmings[1].y == 32,
        "L3 follower climbs adjacent constructed steps")
    try require(stair.terrainEdits[40 * 128 + 37] == true && stair.attributes[40 * 128 + 37] == 0x2020,
        "L3 walking preserves a departed constructed brick")
    var digger = try toolGame(.spade)
    try require(digger.useTool(to: 0, direction: .down), "L3 spade direction")
    try checkPose(digger, 24, 0)
    try checkPose(digger, 24, 6, after: 2)
    try checkPose(digger, 26, 1, after: 3)
    try checkPose(digger, 28, 12, after: 7)
    try checkPose(digger, 24, 4, after: 8)
    digger.step()
    try require(digger.lemmings[0].y == 56 && digger.lemmings[0].quantity == 7 && digger.terrainEdits.values.contains(false), "L3 spade cuts eight-pixel work step")
    var protected = try toolGame(.spade, permanent: true)
    try require(protected.useTool(to: 0, direction: .down), "L3 starts work before collision check")
    protected.step()
    try require(protected.terrainEdits.isEmpty && protected.lemmings[0].quantity == 8, "L3 permanent terrain blocks digging without consumption")
    var reserveRun = try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: tags,
        entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)], total: 20, releaseInterval: 1, releaseDelay: 0))
    for _ in 0..<200 { reserveRun.step() }
    try require(reserveRun.isComplete && reserveRun.saved == 10 && reserveRun.reserve == 10, "L3 reserves are not released after a rescue")
    let empty = [UInt16](repeating: 0x1000, count: 128 * 64)
    var losses = try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: empty,
        entrance: .init(x: 20, y: 60), exits: [.init(x: 110, y: 46)], total: 20, releaseInterval: 1, releaseDelay: 0))
    for _ in 0..<200 { losses.step() }
    try require(losses.released == 20 && losses.lost == 20 && losses.reserve == 0 && losses.isComplete, "L3 deaths release reserve replacements")
    var waterTags = tags
    for y in 40..<64 { for x in 40..<80 { waterTags[y * 128 + x] = 0x1800 } }
    var water = try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: waterTags,
        entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)], total: 1, releaseInterval: 1, releaseDelay: 0))
    for _ in 0..<60 { water.step() }
    try require(water.lemmings[0].state == .drowning && water.lost == 0, "L3 water enters a drowning state")
    for _ in 0..<100 { water.step() }
    try require(water.isComplete && water.lost == 1, "L3 drowning ends the run")
    print("PASS L3 pickups, directional tools, drop, terrain protection and reserves")

    var tallTerrain = [UInt16](repeating: 0x1000, count: 128 * 256)
    for y in 48..<56 { for x in 0..<40 { tallTerrain[y * 128 + x] = 0x20 } }
    for y in 224..<256 { for x in 0..<128 { tallTerrain[y * 128 + x] = 0x20 } }
    func tallRun(umbrella: Bool) throws -> Lemmings3Runtime {
        try .init(configuration: .init(width: 128, height: 256, attributes: tallTerrain,
            entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 222)], total: 1,
            releaseInterval: 1, releaseDelay: 0,
            pickups: umbrella ? [.init(id: 0, tool: .umbrella, x: 20, y: 40)] : []))
    }
    var umbrella = try tallRun(umbrella: true)
    var unprotected = try tallRun(umbrella: false)
    var sawFloating = false
    for _ in 0..<600 {
        let wasFloating = umbrella.lemmings.first?.state == .floating
        umbrella.step(); unprotected.step()
        sawFloating = sawFloating || umbrella.lemmings.first?.state == .floating
        if wasFloating && umbrella.lemmings.first?.state == .walking {
            try checkPose(umbrella, 41, 10)
            try checkPose(umbrella, 41, 12, after: 2)
            try checkPose(umbrella, 4, 2, after: 3)
            try checkPose(umbrella, 0, 4, after: 6)
        }
    }
    try require(sawFloating && umbrella.saved == 1 && umbrella.lemmings[0].tool == nil && unprotected.lost == 1,
                "L3 umbrella prevents a fatal fall and is consumed on landing")
    var clock = try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: tags,
        entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)], total: 1,
        releaseInterval: 1, releaseDelay: 0, timeLimit: 1,
        pickups: [.init(id: 0, tool: .bricks, x: 20, y: 40), .init(id: 1, tool: .clock, x: 20, y: 40)]))
    for _ in 0..<30 { clock.step() }
    try require(clock.bonusSeconds == 60 && !clock.isComplete && clock.lemmings[0].tool == .bricks,
                "L3 clock grants one minute without replacing a carried tool")
    for _ in 0..<30 { clock.step() }
    try require(clock.bonusSeconds == 60, "L3 clock can only be collected once")
    func swimmerRun(quantity: Int) throws -> Lemmings3Runtime {
        try .init(configuration: .init(width: 128, height: 64, attributes: waterTags,
            entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)], total: 1,
            releaseInterval: 1, releaseDelay: 0,
            pickups: [.init(id: 0, tool: .swimmer, x: 20, y: 40, quantity: quantity)]))
    }
    var swimmer = try swimmerRun(quantity: 1)
    for _ in 0..<40 { swimmer.step() }
    try require(swimmer.lemmings[0].state == .swimming && !swimmer.assign(.walker, to: 0),
                "L3 one swimming aid cannot turn in water")
    for _ in 0..<200 { swimmer.step() }
    try require(swimmer.saved == 1 && swimmer.lemmings[0].tool == nil, "L3 swimmer leaves water and consumes its aid")
    var turningSwimmer = try swimmerRun(quantity: 2)
    for _ in 0..<40 { turningSwimmer.step() }
    try require(turningSwimmer.assign(.walker, to: 0) && turningSwimmer.lemmings[0].direction == -1
        && turningSwimmer.lemmings[0].quantity == 1, "L3 second swimming aid permits a turn")
    try checkPose(turningSwimmer, 53, 0, offsetY: 4)
    try checkPose(turningSwimmer, 53, 7, after: 7, offsetY: 4)
    var diver = try swimmerRun(quantity: 1)
    for _ in 0..<60 where diver.lemmings.first?.state != .swimming { diver.step() }
    try checkPose(diver, 56, 0, offsetY: 3)
    try checkPose(diver, 56, 10, after: 10, offsetY: 6)
    try checkPose(diver, 47, 11, after: 11, offsetY: 9)
    for _ in 0..<60 where diver.lemmings[0].state == .swimming { diver.step() }
    try checkPose(diver, 49, 0, offsetY: 11)
    try checkPose(diver, 49, 15, after: 15)
    try checkPose(diver, 50, 4, after: 20)
    try checkPose(diver, 0, after: 21)
    print("PASS L3 action poses, interruptions, water transitions and return to walking")
    print("PASS L3 umbrella, automatic clock, swimming and swimming turns")

    if CommandLine.arguments.count > 1 {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let level = try Lemmings3Level(data: Data(contentsOf: root.appendingPathComponent("LEVELS/LEVEL001.DAT")))
        let style = try Lemmings3Style(directory: root.appendingPathComponent("STYLES"), number: level.style)
        let permanent = try Lemmings3Objects(data: Data(contentsOf: root.appendingPathComponent("LEVELS/PERM001.OBS")))
        let temporary = try Lemmings3Objects(data: Data(contentsOf: root.appendingPathComponent("LEVELS/TEMP001.OBS")))
        var native = try Lemmings3Runtime(level: level, style: style, permanent: permanent, temporary: temporary)
        try require(native.configuration.entrance.x == 44 && native.configuration.entrance.y == 20, "L3 native entrance cell")
        try require(native.configuration.exits.contains { $0.x == 88 && $0.y == 142 }, "L3 native exit cell")
        try require(!native.isSolid(200, 40) && native.isSolid(32, 64), "L3 background and terrain attributes")
        // The final sparse corner at x=144 overlaps the earlier cap at x=152.
        // Its empty upper-right cells must preserve the visible cap's collision.
        for x in 144..<160 {
            try require(native.isSolid(x, 144), "L3 level 1 sparse corner erased the floor at \(x)")
        }
        var floorReplay = native
        var crossedCorner = false
        for _ in 0..<320 {
            if let lem = floorReplay.lemmings.first, lem.state == .walking && lem.y == 144 {
                if lem.x == 184 && lem.direction == 1 { _ = floorReplay.assign(.walker, to: lem.id) }
                if (144..<160).contains(lem.x) {
                    crossedCorner = true
                    try require(lem.y == 144, "L3 walker sank through the visible floor")
                }
            }
            floorReplay.step()
            if let lem = floorReplay.lemmings.first, (144..<160).contains(lem.x), floorReplay.tick > 200 {
                try require(lem.y == 144 && lem.state == .walking, "L3 walker fell into the sparse corner")
            }
        }
        try require(crossedCorner, "L3 floor regression did not cross the overlapping corner")
        let egyptianSix = try Lemmings3Level(data: Data(contentsOf: root.appendingPathComponent("LEVELS/LEVEL206.DAT")))
        let egyptianSixStyle = try Lemmings3Style(directory: root.appendingPathComponent("STYLES"), number: egyptianSix.style)
        let egyptianSixPermanent = try Lemmings3Objects(data: Data(contentsOf: root.appendingPathComponent(String(format: "LEVELS/PERM%03d.OBS", egyptianSix.permanentObjectsReference))))
        let egyptianSixTemporary = try Lemmings3Objects(data: Data(contentsOf: root.appendingPathComponent(String(format: "LEVELS/TEMP%03d.OBS", egyptianSix.temporaryObjectsReference))))
        var egyptianSixRun = try Lemmings3Runtime(level: egyptianSix, style: egyptianSixStyle,
            permanent: egyptianSixPermanent, temporary: egyptianSixTemporary, total: 20)
        while egyptianSixRun.tick < 511 { egyptianSixRun.step() }
        try require(egyptianSixRun.lemmings.first { $0.id == 1 }?.x == 32
            && egyptianSixRun.lemmings.first { $0.id == 1 }?.y == 112,
            "L3 Egyptian 6 reaches the eight-pixel ledge")
        egyptianSixRun.step()
        try require(egyptianSixRun.lemmings.first { $0.id == 1 }?.x == 31
            && egyptianSixRun.lemmings.first { $0.id == 1 }?.y == 104,
            "L3 Egyptian 6 steps up the supported eight-pixel ledge")
        while egyptianSixRun.tick < 527 { egyptianSixRun.step() }
        try require(egyptianSixRun.useTool(to: 1, direction: .up), "L3 Egyptian 6 starts the source-guided brick stack")
        while egyptianSixRun.tick < 775 { egyptianSixRun.step() }
        try require(egyptianSixRun.lemmings.first { $0.id == 1 }?.y == 40
            && egyptianSixRun.lemmings.first { $0.id == 1 }?.quantity == 0,
            "L3 Egyptian 6 stack reaches the upper Shimmy pickup")
        while egyptianSixRun.tick < 850 { egyptianSixRun.step() }
        try require(egyptianSixRun.useTool(to: 1, direction: .right), "L3 Egyptian 6 uses the Shimmy pickup")
        while egyptianSixRun.tick < 925 { egyptianSixRun.step() }
        try require(egyptianSixRun.lemmings.first { $0.id == 1 }.map { $0.x >= 160 } == true,
            "L3 Egyptian 6 crosses the gap with Shimmy")
        print("PASS L3 Egyptian 6 eight-pixel step, brick stack and Shimmy route segment")
        for _ in 0..<5000 where !native.isComplete {
            for lem in native.lemmings where lem.state == .walking && lem.y >= 144 && lem.x > 104 {
                if lem.direction == 1 { _ = native.assign(.walker, to: lem.id) }
                if lem.y > 144 { _ = native.assign(.jumper, to: lem.id) }
            }
            native.step()
        }
        try require(native.saved == 10 && native.reserve == 10 && native.survivors == 20 && native.isComplete, "L3 first tutorial: saved \(native.saved), reserve \(native.reserve), ticks \(native.tick)")
        print("PASS native L3 first tutorial: 10 rescued, 10 in reserve, \(native.tick) experimental ticks")
        var campaign = try Lemmings3ClassicCampaign(root: root)
        try require(campaign.advance(after: native) && campaign.index == 1 && campaign.population == 20, "L3 carries reserves and survivors forward")
        let progress = try JSONDecoder().decode(Lemmings3ClassicCampaign.Progress.self, from: JSONEncoder().encode(campaign.progress))
        var restored = try Lemmings3ClassicCampaign(root: root)
        try restored.restore(progress)
        try require(restored.progress == campaign.progress, "L3 progress round trip")
        let finalIndex = restored.levels.count - 1
        var completion = Lemmings3ClassicCampaign.Progress(index: finalIndex, population: 20,
            completed: Dictionary(uniqueKeysWithValues: (0...finalIndex).map { ($0, 1) }), tribe: .classic)
        completion.completed[finalIndex] = 49
        try restored.restore(completion)
        try require(!restored.hasCompletedTribe, "L3 accepted a tribe finale below 50 survivors")
        completion.completed[finalIndex] = Lemmings3ClassicCampaign.requiredTribeSurvivors
        try restored.restore(completion)
        try require(restored.hasCompletedTribe, "L3 rejected a recorded 50-survivor tribe finale")
        completion.completed.removeValue(forKey: 15)
        try restored.restore(completion)
        try require(restored.hasCompletedTribe, "L3 rejected a 50-survivor finale after an earlier level skip")
        try restored.restore(progress)
        var invalid = restored.progress
        invalid.population = 1000
        var rejectedProgress = false
        do { try restored.restore(invalid) } catch { rejectedProgress = true }
        try require(rejectedProgress && restored.progress == progress, "L3 rejects impossible population without mutation")
        try require(!restored.record(native), "L3 rejects a result from another level")
        var skipping = restored
        try require(skipping.canSkipLevel && skipping.skipLevel() && skipping.index == 2 && skipping.population == restored.population
            && skipping.completed[1] == nil, "An L3 skip must open the next level with the same population")
        try skipping.select(0)
        try require(!skipping.canSkipLevel, "A completed L3 level took a skip")
        try skipping.select(29)
        try require(!skipping.skipLevel() && skipping.index == 29, "The last L3 level took a skip")
        print("PASS L3 skips keep the population and never pass a completed or final level")
        for number in 2...30 {
            let candidate = campaign.levels[number - 1]
            let perm = try Lemmings3Objects(data: Data(contentsOf: root.appendingPathComponent(String(format: "LEVELS/PERM%03d.OBS", candidate.permanentObjectsReference))))
            let temp = try Lemmings3Objects(data: Data(contentsOf: root.appendingPathComponent(String(format: "LEVELS/TEMP%03d.OBS", candidate.temporaryObjectsReference))))
            var run = try Lemmings3Runtime(level: candidate, style: style, permanent: perm, temporary: temp,
                total: number == 3 ? campaign.population : 20)
            if number == 7 {
                try require(run.configuration.pickups.contains { $0.tool == .shimmy && $0.quantity == 8 },
                    "L3 Classic 7 imports the original Shimmy pickup")
            }
            for _ in 0..<100 { run.step() }
            try require(run.released > 0, "L3 native level smoke test \(number)")
            try require(run.creatures.count == candidate.enemyCount, "L3 native creature count \(number)")
            if [16, 20, 22].contains(number) { try require(!run.configuration.additionalEntrances.isEmpty, "L3 native multi-hatch level \(number)") }
            if number == 19 { try require(!run.configuration.traps.isEmpty, "L3 native rockfall trap") }
            if number == 20 {
                for _ in 0..<173 { run.step() }
                let before = run.lemmings.first { $0.id == 3 }
                try require(before?.x == 135 && before?.y == 138 && before?.direction == 1,
                    "L3 Classic 20 reaches the original eight-pixel stair contact")
                run.step()
                let after = run.lemmings.first { $0.id == 3 }
                try require(after?.x == 136 && after?.y == 130 && after?.direction == 1,
                    "L3 Classic 20 climbs the original stair without a tool")
            }
            if number == 28 {
                for _ in 0..<36 { run.step() }
                let before = run.lemmings.first { $0.id == 2 }
                try require(before?.x == 159 && before?.y == 368 && before?.direction == 1,
                    "L3 Classic 28 reaches the eight-pixel stair contact")
                run.step()
                let after = run.lemmings.first { $0.id == 2 }
                try require(after?.x == 160 && after?.y == 360 && after?.direction == 1,
                    "L3 Classic 28 climbs the supplied stair without a tool")
            }
            if number == 23 {
                while !run.isComplete && run.tick < 179 { run.step() }
                try require(run.tick == 179, "L3 Classic 23 stays active until the first short stair")
                let firstBefore = run.lemmings.first { $0.id == 3 }
                try require(firstBefore?.x == 159 && firstBefore?.y == 280 && firstBefore?.direction == 1,
                    "L3 Classic 23 reaches the first original short stair")
                run.step()
                let firstAfter = run.lemmings.first { $0.id == 3 }
                try require(firstAfter?.x == 160 && firstAfter?.y == 272 && firstAfter?.direction == 1,
                    "L3 Classic 23 climbs the first original short stair")
                while !run.isComplete && run.tick < 392 { run.step() }
                try require(run.tick == 392, "L3 Classic 23 stays active until the second short stair")
                let secondBefore = run.lemmings.first { $0.id == 3 }
                try require(secondBefore?.x == 327 && secondBefore?.y == 360 && secondBefore?.direction == 1,
                    "L3 Classic 23 reaches the second original short stair")
                run.step()
                let secondAfter = run.lemmings.first { $0.id == 3 }
                try require(secondAfter?.x == 328 && secondAfter?.y == 352 && secondAfter?.direction == 1,
                    "L3 Classic 23 climbs the second original short stair")
            }
            if number == 5 {
                try require(run.creatures.count == 1 && run.creatures[0].kind == .fatale, "L3 Classic 5 decodes native Fatale placement")
                var badHeader = candidate.rawData; badHeader[28] = 0; badHeader[29] = 0
                var rejectedCount = false
                do { _ = try Lemmings3Runtime(level: Lemmings3Level(data: badHeader), style: style, permanent: perm, temporary: temp) }
                catch { rejectedCount = true }
                try require(rejectedCount, "L3 rejects creature-count mismatches")
            }
            if number == 3 {
                try require(run.configuration.traps.count == 4, "L3 Classic 3 decodes all four native traps")
                for _ in 0..<4000 where !run.isComplete {
                    for lem in run.lemmings where lem.state == .walking && lem.tool == .spade && lem.x >= 52 && lem.x <= 60 && lem.y < 136 {
                        _ = run.useTool(to: lem.id, direction: .down)
                    }
                    run.step()
                }
                try require(run.isComplete && run.saved == 10 && run.lost == 1 && run.reserve == 11, "L3 Classic 3 spade replay completes with carried population")
                try require(campaign.advance(after: run) && campaign.index == 3 && campaign.population == 21, "L3 advances from level 3 and retains reserves")
                print("PASS L3 Classic 3 spade replay: \(run.saved) rescued, \(run.reserve) in reserve, \(run.lost) lost, \(run.tick) experimental ticks")
            }
            print("PASS L3 Classic \(number): \(run.pickups.count) tool boxes, \(run.configuration.extras.count) extra lemmings")
            if number == 2 {
                for _ in 0..<5000 where !run.isComplete {
                    for lem in run.lemmings where lem.tool == .spade && lem.state == .walking {
                        if lem.y == 88 { _ = run.useTool(to: lem.id, direction: .down) }
                        else if lem.y == 120 && lem.direction > 0 && run.isSolid(lem.x + 1, lem.y - 8) { _ = run.useTool(to: lem.id, direction: .right) }
                    }
                    run.step()
                }
                try require(run.isComplete && run.saved == 12 && run.reserve == 10 && run.lost == 0, "L3 Classic 2 tool replay saves the band and both prisoners")
                try require(run.terrainEdits.values.contains(false), "L3 Classic 2 replay uses destructive work")
                try require(campaign.advance(after: run) && campaign.index == 2 && campaign.population == 22, "L3 carries rescued prisoners to the next level")
                print("PASS L3 Classic 2 tool replay: 12 rescued, 10 in reserve, \(run.tick) experimental ticks")
            }
        }
        let egypt27 = try Lemmings3Level(data: Data(contentsOf: root.appendingPathComponent("LEVELS/LEVEL227.DAT")))
        let egyptStyle = try Lemmings3Style(directory: root.appendingPathComponent("STYLES"), number: egypt27.style)
        let egyptPerm = try Lemmings3Objects(data: Data(contentsOf: root.appendingPathComponent("LEVELS/PERM227.OBS")))
        let egyptTemp = try Lemmings3Objects(data: Data(contentsOf: root.appendingPathComponent("LEVELS/TEMP227.OBS")))
        var egyptStairs = try Lemmings3Runtime(level: egypt27, style: egyptStyle, permanent: egyptPerm, temporary: egyptTemp)
        for _ in 0..<130 { egyptStairs.step() }
        try require(egyptStairs.lemmings.first(where: { $0.id == 1 })?.x == 111 &&
                    egyptStairs.lemmings.first(where: { $0.id == 1 })?.y == 152,
            "L3 Egyptian 27 reaches the original yellow stair contact")
        egyptStairs.step()
        try require(egyptStairs.lemmings.first(where: { $0.id == 1 })?.x == 112 &&
                    egyptStairs.lemmings.first(where: { $0.id == 1 })?.y == 144,
            "L3 Egyptian 27 climbs the connected source stairs")
        print("PASS L3 Egyptian 27 connected source stairs")
        let egypt25 = try Lemmings3Level(data: Data(contentsOf: root.appendingPathComponent("LEVELS/LEVEL225.DAT")))
        let egypt25Perm = try Lemmings3Objects(data: Data(contentsOf: root.appendingPathComponent("LEVELS/PERM225.OBS")))
        let egypt25Temp = try Lemmings3Objects(data: Data(contentsOf: root.appendingPathComponent("LEVELS/TEMP225.OBS")))
        let egypt25Run = try Lemmings3Runtime(level: egypt25, style: egyptStyle,
            permanent: egypt25Perm, temporary: egypt25Temp)
        try require(egypt25Run.pickups.count == 66 && egypt25Run.pickups.allSatisfy {
            $0.tool == .grenade && $0.quantity == 4
        }, "L3 Egyptian 25 imports all 66 four-grenade boxes")
        print("PASS L3 Egyptian 25 grenade boxes")
        let expectedCycles = [200: 28, 202: 33, 203: 26, 994: 28, 995: 14, 996: 26, 102: 13, 103: 28, 104: 24]
        var checkedTraps: Set<Int> = []
        for tribe in Lemmings3ClassicCampaign.Tribe.allCases {
            let bank = try Lemmings3Style(directory: root.appendingPathComponent("STYLES"), number: tribe.rawValue).permanent
            let prefix = String(format: "GRAPHICS/TRIBE%03d", tribe.spriteStyle)
            let actors = try Lemmings3Sprites(index: Data(contentsOf: root.appendingPathComponent(prefix + ".IND")),
                                              commands: Data(contentsOf: root.appendingPathComponent(prefix + ".CMP")))
            for object in bank.objects.values where expectedCycles[object.identifier] != nil {
                let nativeTags = try bank.attributes(object: object.identifier)
                let nativeCells = nativeTags.indices.filter { nativeTags[$0] & 0x4000 != 0 }
                try require(!nativeCells.isEmpty && object.animationMode == 1, "L3 native trap has trigger cells and repeat mode")
                let minX = nativeCells.map { $0 % object.columns * 8 }.min()!
                let minY = nativeCells.map { $0 / object.columns * 2 }.min()!
                let cells = nativeCells.map { Lemmings3Runtime.Point(x: 40 + $0 % object.columns * 8 - minX, y: 46 + $0 / object.columns * 2 - minY) }
                let nativeTrap = Lemmings3Runtime.Trap(id: object.identifier, cells: cells, frameCount: object.frameCount,
                    startFrame: object.animationStartFrame, frameDelay: object.animationFrameDelay,
                    cyclePause: object.animationCyclePause, subtype: object.flags & 0xff)
                try require(nativeTrap.cycleTicks == expectedCycles[object.identifier], "L3 native trap cycle \(object.identifier)")
                var fixtureTags = tags
                for cell in cells { for y in cell.y..<(cell.y + 2) { for x in cell.x..<(cell.x + 8) { fixtureTags[y * 128 + x] = 0x4000 } } }
                let fixture = Lemmings3Runtime.Configuration(width: 128, height: 64, attributes: fixtureTags,
                    entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)], total: 1,
                    releaseInterval: 1, releaseDelay: 0, traps: [nativeTrap])
                var run = try Lemmings3Runtime(configuration: fixture)
                try require(run.trapFrame(id: nativeTrap.id) == 1, "L3 native trap idle frame")
                for _ in 0..<80 where run.lemmings.first?.state != .trapped { run.step() }
                try require(run.lemmings.first?.state == .trapped, "L3 native trigger captures \(nativeTrap.id)")
                try checkVictim(run, trap: nativeTrap, bank: actors)
                var left = try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: fixtureTags,
                    entrance: fixture.entrance, exits: fixture.exits, total: 1, releaseDelay: 1000,
                    extras: [.init(x: cells[0].x, y: cells[0].y + 1, direction: -1)], traps: [nativeTrap]))
                left.step()
                try require(run.lemmings[0].direction == 1 && left.lemmings.first?.direction == -1,
                            "L3 trap \(nativeTrap.id) must capture from both directions.")
                try checkVictim(left, trap: nativeTrap, bank: actors)
                for elapsed in 0..<nativeTrap.cycleTicks {
                    let expectedFrame = 1 + max(0, elapsed - nativeTrap.cyclePause) / (nativeTrap.frameDelay + 1)
                    try require(run.trapFrame(id: nativeTrap.id) == expectedFrame, "L3 trap frame timing \(nativeTrap.id) at \(elapsed)")
                    run.step()
                }
                try require(run.lost == 1 && run.trapFrame(id: nativeTrap.id) == 1, "L3 native trap finishes and returns to its idle frame")
                let crowdConfig = Lemmings3Runtime.Configuration(width: 128, height: 64, attributes: fixtureTags,
                    entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)], total: 2,
                    releaseInterval: 1, releaseDelay: 0, traps: [nativeTrap])
                var crowd = try Lemmings3Runtime(configuration: crowdConfig)
                for _ in 0..<80 where !crowd.lemmings.contains(where: { $0.state == .trapped }) { crowd.step() }
                crowd.step(); crowd.step()
                try require(crowd.lemmings.filter { $0.state == .trapped }.count == 1 && crowd.lemmings.contains { $0.id == 1 && $0.state == .walking }, "L3 native busy trap ignores a second arrival \(nativeTrap.id)")
                var rearmed = try Lemmings3Runtime(configuration: .init(width: 128, height: 64, attributes: fixtureTags,
                    entrance: .init(x: 20, y: 40), exits: [.init(x: 110, y: 46)], total: 2,
                    releaseInterval: 100, releaseDelay: 0, traps: [nativeTrap]))
                for _ in 0..<300 { rearmed.step() }
                try require(rearmed.lost == 2, "L3 native trap rearms for a later arrival \(nativeTrap.id)")
                checkedTraps.insert(object.identifier)
            }
        }
        try require(checkedTraps == Set(expectedCycles.keys), "L3 all nine native trap definitions tested")
        print("PASS L3 nine native traps, both victim directions, sprite bounds, capture timing and cooldown")
        for tribe in [Lemmings3ClassicCampaign.Tribe.shadow, .egyptian] {
            var tribeCampaign = try Lemmings3ClassicCampaign(root: root, tribe: tribe)
            let tribeStyle = try Lemmings3Style(directory: root.appendingPathComponent("STYLES"), number: tribe.rawValue)
            try require(try tribeStyle.constructionTile().pixels.count == 64, "L3 native construction tile for \(tribe.title)")
            try tribeCampaign.select(9)
            let savedTribe = try JSONDecoder().decode(Lemmings3ClassicCampaign.Progress.self, from: JSONEncoder().encode(tribeCampaign.progress))
            var restoredTribe = try Lemmings3ClassicCampaign(root: root, tribe: tribe)
            try restoredTribe.restore(savedTribe)
            try require(restoredTribe.index == 9 && restoredTribe.tribe == tribe, "L3 tribe progress round trip")
            var crossTribeRejected = false
            do { try restoredTribe.restore(campaign.progress) } catch { crossTribeRejected = true }
            try require(crossTribeRejected && restoredTribe.index == 9, "L3 rejects another tribe's progress without mutation")
            var loaded = 0
            for (index, candidate) in tribeCampaign.levels.enumerated() {
                let number = tribe.firstLevel + index
                let perm = try Lemmings3Objects(data: Data(contentsOf: root.appendingPathComponent(String(format: "LEVELS/PERM%03d.OBS", candidate.permanentObjectsReference))))
                let temp = try Lemmings3Objects(data: Data(contentsOf: root.appendingPathComponent(String(format: "LEVELS/TEMP%03d.OBS", candidate.temporaryObjectsReference))))
                var run = try Lemmings3Runtime(level: candidate, style: tribeStyle, permanent: perm, temporary: temp)
                let dosFirstHatch: (x: Int, y: Int)? = switch number {
                case 105: (260, 48)
                case 110: (260, 22)
                case 116: (36, 16)
                case 219: (276, 16)
                default: nil
                }
                if let dosFirstHatch {
                    try require(run.configuration.entrance.x == dosFirstHatch.x &&
                                run.configuration.entrance.y == dosFirstHatch.y,
                        "L3 original DOS first hatch position for level \(number)")
                    var firstRelease = run
                    for _ in 0...candidate.releaseDelay { firstRelease.step() }
                    try require(firstRelease.released == 1 &&
                                firstRelease.lemmings.first(where: { $0.id == candidate.extraLemmings })?.x == dosFirstHatch.x,
                        "L3 original DOS first hatch release for level \(number)")
                }
                if tribe == .shadow && index == 3 {
                    try require(run.creatures.count == 1 && run.creatures[0].kind == .buzzard && !run.creatures[0].alive,
                        "L3 Shadow 4 placed Buzzard stays inert as in the original DOS hatch run")
                    var inert = run
                    for _ in 0..<451 { inert.step() }
                    try require(inert.creatures[0].x == run.creatures[0].x && inert.creatures[0].y == run.creatures[0].y &&
                        inert.lemmings.filter { $0.id >= candidate.extraLemmings }.allSatisfy { $0.state != .dead },
                        "L3 Shadow 4 hatch avoids the inactive Buzzard")
                }
                if tribe == .shadow && index == 20 {
                    try require(run.creatures.count == 1 && run.creatures[0].kind == .buzzard && !run.creatures[0].alive,
                        "L3 Shadow 21 placed Buzzard stays inert as in the original DOS hatch run")
                    var inert = run
                    for _ in 0..<451 { inert.step() }
                    try require(inert.creatures[0].x == run.creatures[0].x && inert.creatures[0].y == run.creatures[0].y &&
                        inert.lemmings.first(where: { $0.id == 0 })?.state != .dead,
                        "L3 Shadow 21 prisoner survives the inactive Buzzard")
                }
                if tribe == .shadow && index == 21 {
                    let hatchBuzzard = run.creatures.first(where: { $0.id == 33 })
                    try require(run.creatures.count == 3 && hatchBuzzard?.kind == .buzzard && hatchBuzzard?.alive == false,
                        "L3 Shadow 22 hatch Buzzard stays out of the source no-input hatch corridor")
                    var hatch = run
                    for _ in 0..<345 { hatch.step() }
                    try require(hatch.creatures.first(where: { $0.id == 33 })?.alive == false &&
                        hatch.lemmings.filter { $0.id >= candidate.extraLemmings }.allSatisfy { $0.state != .dead },
                        "L3 Shadow 22 no-input hatch avoids the source-clear Buzzard corridor")
                }
                if tribe == .shadow && index == 6 {
                    try require(run.creatures.contains { $0.kind == .mole && $0.direction == 1 && $0.digDirection == .right },
                        "L3 Shadow 7 Mole starts in the source-captured rightward direction")
                    var corridor = try Lemmings3Runtime(level: candidate, style: tribeStyle,
                        permanent: perm, temporary: temp, total: 22)
                    for _ in 0..<32 { corridor.step() }
                    try require(corridor.creatures.contains { $0.kind == .mole && (188...208).contains($0.x) &&
                        $0.y == 112 && $0.direction == 1 },
                        "L3 Shadow 7 Mole reaches the captured right patrol position")
                    for _ in 32..<96 { corridor.step() }
                    try require(corridor.creatures.contains { $0.kind == .mole && (112...136).contains($0.x) &&
                        $0.y == 112 && $0.direction == -1 },
                        "L3 Shadow 7 Mole reaches the captured left patrol position")
                    for _ in 96..<172 { corridor.step() }
                    try require(corridor.creatures.contains { $0.kind == .mole && (188...208).contains($0.x) &&
                        $0.y == 112 && $0.direction == -1 },
                        "L3 Shadow 7 Mole returns to the captured right patrol position")
                    for _ in 172..<3000 { corridor.step() }
                    try require(corridor.creatures.contains { $0.kind == .mole && (116...208).contains($0.x) && $0.y == 112 } &&
                        corridor.attributes[104 * 320 + 110] == 0x20 && corridor.lost == 0,
                        "L3 Shadow 7 Mole patrols the DOS corridor without losing the hatch")
                    var steelTerrain = Array(repeating: UInt16(0x1000), count: 320 * 200)
                    for y in 112..<200 {
                        for x in 0..<320 { steelTerrain[y * 320 + x] = 0x20 }
                    }
                    for y in 96..<112 {
                        for x in 200..<208 { steelTerrain[y * 320 + x] = 0x60 }
                    }
                    var steelContact = try Lemmings3Runtime(configuration: .init(width: 320, height: 200,
                        attributes: steelTerrain, entrance: .init(x: 16, y: 40), exits: [.init(x: 300, y: 100)],
                        total: 1, releaseInterval: 1000, releaseDelay: 1000,
                        creatures: [.init(id: 0, kind: .mole, x: 160, y: 110, direction: 1)]))
                    for _ in 0..<26 { steelContact.step() }
                    try require(steelContact.creatures.first.map {
                        $0.x == 192 && $0.y == 112 && $0.direction == -1 && $0.digDirection == .downLeft
                    } == true, "L3 Mole starts a down-left tunnel at the source steel contact")
                    for _ in 26..<35 { steelContact.step() }
                    try require(steelContact.creatures.first.map {
                        $0.x == 192 && $0.y == 112 && $0.digDirection == .downLeft
                    } == true, "L3 Mole holds its source steel reaction through tick 35")
                    steelContact.step()
                    try require(steelContact.creatures.first.map {
                        $0.x == 190 && $0.y == 113 && $0.digDirection == .downLeft
                    } == true, "L3 Mole starts diagonal movement at source tick 36")
                }
                if tribe == .egyptian && index == 12 {
                    try require(run.creatures.contains { $0.kind == .mole && $0.direction == -1 && $0.digDirection == .left },
                        "L3 Egyptian 13 Mole starts in the source-captured leftward direction")
                }
                if tribe == .shadow && index == 17 {
                    try require(run.lemmings.count == 8 && [4, 5, 6].allSatisfy {
                        run.lemmings[$0].tool == .grenade && run.lemmings[$0].quantity == 4
                    }, "L3 Shadow 18 right-hand prisoners start with four grenades")
                    var armed = run
                    for _ in 0..<60 { armed.step() }
                    try require(armed.useTool(to: 4, direction: .right) && armed.lemmings[4].quantity == 3 && armed.explosives.count == 1,
                        "L3 Shadow 18 prisoner throws a grenade from initial stock")
                    let permBytes = try Data(contentsOf: root.appendingPathComponent("LEVELS/PERM118.OBS"))
                    var shortPermBytes = Data()
                    var extrasKept = 0
                    for offset in stride(from: 0, to: permBytes.count, by: 6) {
                        let identifier = Int(permBytes[offset]) | Int(permBytes[offset + 1]) << 8
                        if identifier == 10007 {
                            extrasKept += 1
                            if extrasKept > 3 { continue }
                        }
                        shortPermBytes.append(contentsOf: permBytes[offset..<(offset + 6)])
                    }
                    var shortLevelBytes = candidate.rawData
                    shortLevelBytes[22] = 3
                    let short = try Lemmings3Runtime(level: Lemmings3Level(data: shortLevelBytes),
                        style: tribeStyle, permanent: Lemmings3Objects(data: shortPermBytes), temporary: temp, total: 1)
                    try require(short.lemmings.count == 3 && short.lemmings.allSatisfy { $0.tool == nil },
                        "L3 Shadow 18 stock requires all three right-hand prisoners")
                }
                for _ in 0..<100 { run.step() }
                try require(run.released > 0 && run.creatures.count == candidate.enemyCount, "L3 native tribe release test \(number)")
                if tribe == .shadow && index == 0 {
                    run = try Lemmings3Runtime(level: candidate, style: tribeStyle, permanent: perm, temporary: temp)
                    for _ in 0..<2000 where !run.isComplete && run.saved < 9 {
                        for lem in run.lemmings where lem.state == .walking {
                            let fetchBricks = lem.tool == nil && lem.y == 140 && lem.x > 271 && lem.x < 300 && run.pickups.contains { $0.quantity > 0 }
                            if (fetchBricks && lem.direction > 0) || (!fetchBricks && lem.direction < 0) { _ = run.assign(.walker, to: lem.id) }
                            if lem.tool == .bricks && lem.x >= 272 && lem.y > 96 {
                                _ = run.useTool(to: lem.id, direction: .upRight)
                            } else if run.isSolid(lem.x + 12, lem.y - 1) || (lem.y < 140 && !run.isSolid(lem.x + 4, lem.y)) {
                                _ = run.assign(.jumper, to: lem.id)
                            }
                        }
                        for lem in run.lemmings where lem.state == .building && lem.y <= 92 { _ = run.assign(.walker, to: lem.id) }
                        run.step()
                    }
                    try require(run.saved == 9 && run.lost == 0 && !run.isComplete && !run.terrainEdits.isEmpty, "L3 Shadow 1 bridge and jumper route rescues nine")
                    run.abort()
                    try require(run.isComplete && run.saved == 9 && run.lost == 1 && run.reserve == 10, "L3 end run retains saved lemmings and reserves")
                    let endedTick = run.tick
                    run.abort(); run.step()
                    try require(run.tick == endedTick && run.lost == 1 && run.survivors == 19 && !run.assign(.walker, to: 1), "L3 ended run is terminal and repeat-safe")
                    var sequence = try Lemmings3ClassicCampaign(root: root, tribe: .shadow)
                    try require(sequence.advance(after: run) && sequence.index == 1 && sequence.population == 19, "L3 Shadow completion advances with surviving reserves")
                    print("PASS L3 Shadow 1 bridge/jumper replay: 9 rescued, 1 abandoned, 10 in reserve, \(run.tick) experimental ticks, campaign advances")
                }
                if tribe == .egyptian && index == 0 {
                    for _ in 0..<5000 where !run.isComplete {
                        for lem in run.lemmings where lem.state == .walking && lem.tool == .spade && lem.x >= 240 && lem.y <= 80 {
                            _ = run.useTool(to: lem.id, direction: .down)
                        }
                        run.step()
                    }
                    try require(run.saved == 10 && run.lost == 0 && run.reserve == 10 && run.isComplete, "L3 Egyptian 1 spade replay")
                    var sequence = try Lemmings3ClassicCampaign(root: root, tribe: .egyptian)
                    try require(sequence.advance(after: run) && sequence.index == 1 && sequence.population == 20, "L3 Egyptian completion advances with survivors")
                    print("PASS L3 Egyptian 1 spade replay: 10 rescued, 10 in reserve, \(run.tick) experimental ticks, campaign advances")
                }
                loaded += 1
            }
            try require(loaded == 30, "L3 full tribe load coverage")
            print("PASS L3 \(tribe.title): all \(loaded) levels release, isolated progress")
        }
    }
} catch {
    FileHandle.standardError.write(Data("FAIL: \(error)\n".utf8))
    exit(1)
}
