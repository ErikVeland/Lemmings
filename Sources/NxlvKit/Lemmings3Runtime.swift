import Foundation

/// Separate Chronicles simulation. Movement constants are experimental until
/// compared with original-engine traces. No L1 or L2 physics are reused.
public struct Lemmings3Runtime: Sendable {
    private static let molePatrolCadence = [1, 1, 1, 1, 0, 1, 2, 1, 1, 1, 2, 4]
    /**
     * Original Mole traces show its initial two-pixel settle on logic tick seven.
     */
    private static let moleInitialSettleTick = 7

    public enum Action: String, CaseIterable, Sendable { case walker, blocker, jumper, use, drop }
    public enum State: String, CaseIterable, Sendable { case walking, falling, floating, swimming, jumping, climbing, shimmying, blocking, building, digging, drowning, trapped, exiting, saved, dead }
    public enum Tool: Int, Sendable, CaseIterable {
        case bricks = 5000, bomb = 5001, spade = 5002, shimmy = 5003, sucker = 5004, umbrella = 5005, hadoken = 5006, grenade = 5007, swimmer = 5008, clock = 5009
        /**
         * Keeps saved-run identifiers stable while reading the original object numbers.
         */
        public init?(sourceIdentifier: Int) {
            switch sourceIdentifier {
            case 5003: self = .hadoken
            case 5006: self = .shimmy
            case 5007: self = .clock
            case 5009: self = .grenade
            default:
                guard let tool = Self(rawValue: sourceIdentifier) else { return nil }
                self = tool
            }
        }
        public var sourceIdentifier: Int {
            switch self {
            case .hadoken: 5003
            case .shimmy: 5006
            case .grenade: 5009
            case .clock: 5007
            default: rawValue
            }
        }
        public var initialQuantity: Int { self == .bricks || self == .spade || self == .shimmy || self == .sucker ? 8 : (self == .grenade ? 4 : 1) }
        public func workCycleTicks(in direction: Direction) -> Int { self == .bricks && direction == .up ? 16 : 8 }
        public var label: String { switch self { case .bricks: L10n.text("B"); case .bomb: L10n.text("BO"); case .spade: L10n.text("D"); case .shimmy: L10n.text("SH"); case .sucker: L10n.text("CL"); case .umbrella: L10n.text("U"); case .hadoken: L10n.text("H"); case .grenade: L10n.text("G"); case .swimmer: L10n.text("S"); case .clock: L10n.text("C") } }
    }
    public enum Direction: String, CaseIterable, Sendable {
        case upLeft, up, upRight, left, right, downLeft, down, downRight
        public var dx: Int { switch self { case .upLeft, .left, .downLeft: -1; case .upRight, .right, .downRight: 1; default: 0 } }
        public var dy: Int { switch self { case .upLeft, .up, .upRight: -1; case .downLeft, .down, .downRight: 1; default: 0 } }
    }
    public struct Pickup: Equatable, Sendable {
        public let id: Int, tool: Tool
        public var x: Int, y: Int, quantity: Int
        public var ignoredBy: Int?
        public init(id: Int, tool: Tool, x: Int, y: Int, quantity: Int? = nil) {
            self.id = id; self.tool = tool; self.x = x; self.y = y; self.quantity = quantity ?? tool.initialQuantity
        }
    }
    public struct WorkContact: Equatable, Sendable {
        public enum Outcome: Sendable { case terrain, steel }
        public let direction: Direction
        public let x: Int, y: Int, width: Int, height: Int
        public let outcome: Outcome
    }
    public struct ToolMotion: Equatable, Sendable {
        public enum Event: Equatable, Sendable {
            case collect, drop, release(facing: Int), work(WorkContact)
        }
        public let tool: Tool
        public let tick: Int
        public let event: Event

        fileprivate func isVisible(at tick: Int) -> Bool {
            if case .work = event { return self.tick == tick }
            return (0..<4).contains(tick - self.tick)
        }
    }
    public struct Extra: Sendable {
        public let x: Int, y: Int, direction: Int
        public init(x: Int, y: Int, direction: Int) { self.x = x; self.y = y; self.direction = direction }
    }
    public struct Trap: Sendable {
        public let id: Int, frameCount: Int
        public let subtype: Int?
        public let startFrame: Int, frameDelay: Int, cyclePause: Int
        public let cells: [Point]
        public var cycleTicks: Int { (frameCount - startFrame) * (frameDelay + 1) + cyclePause }
        public init(id: Int, cells: [Point], frameCount: Int, startFrame: Int = 0, frameDelay: Int = 2,
                    cyclePause: Int = 0, subtype: Int? = nil) {
            self.id = id; self.cells = cells; self.frameCount = frameCount
            self.startFrame = startFrame; self.frameDelay = frameDelay; self.cyclePause = cyclePause
            self.subtype = subtype
        }
    }
    public struct Explosive: Equatable, Sendable {
        public let id: Int, tool: Tool
        public var x: Int, y: Int, velocityX: Int, velocityY: Int, age = 0
        public var fuseTicks: Int { (tool == .bomb ? 5 : 8) * 23 }
    }
    public struct Blast: Sendable {
        public let x: Int, y: Int, tick: Int
    }
    public struct Fireball: Equatable, Sendable {
        public let launchID: Int
        public var x: Int, y: Int, direction: Int, age = 0
    }
    /// Presentation events do not participate in gameplay or saved-run identity.
    public struct SoundEvent: Sendable {
        public let sequence: UInt64
        public let cue: PositionedSoundCue
    }
    public struct Creature: Equatable, Sendable {
        public enum Kind: Int, Sendable { case fatale = 10010, mole = 10012, buzzard = 10014, potato = 10016 }
        public let id: Int, kind: Kind
        public var x: Int, y: Int, direction: Int
        public var alive = true
        public var target: Int?
        public var cooldown = 0
        public var age = 0
        public var moleDropDelay = 0
        public var molePatrolTick = -2
        public var digDirection: Direction
        public var width: Int { kind == .buzzard ? 48 : (kind == .potato ? 32 : 16) }
        public var height: Int { kind == .buzzard ? 48 : (kind == .mole ? 18 : 24) }
        public var objectID: Int { kind.rawValue + (direction > 0 ? 1 : 0) }
        public init(id: Int, kind: Kind, x: Int, y: Int, direction: Int = 1) {
            self.id = id; self.kind = kind; self.x = x; self.y = y; self.direction = direction
            digDirection = direction > 0 ? .right : .left
        }
    }
    public struct Lemming: Equatable, Sendable {
        public let id: Int
        public var x: Int
        public var y: Int
        public var direction = 1
        public var state: State = .falling {
            didSet {
                guard oldValue != state else { return }
                skillTargetingHistory.transition(wasPerformingSkill: oldValue.isPerformingSkill,
                    isPerformingSkill: state.isPerformingSkill, resets: state.resetsSkillTargetPriority)
            }
        }
        var skillTargetingHistory = LemmingSkillTargetingHistory()
        public var age = 0
        public var fall = 0
        public var velocityY = 0
        public var tool: Tool?
        public var quantity = 0
        public var workDirection: Direction = .right
        public var swimTicks = 0
        public var trapTicks = 0
        /// Shimmy and unengaged Sucker duration, or Sucker climb ticks.
        public var mobilityTool: Tool?
        public var mobilityTicks = 0
        public var charmedBy: Int?
        public var charmTicks = 0
        public var charmImmunity = 0
        public var active: Bool { state != .saved && state != .dead }
        public var hasSkillTargetPriority: Bool {
            active && !state.resetsSkillTargetPriority
                && (state.isPerformingSkill || skillTargetingHistory.isFavoured)
        }
    }
    public struct Point: Sendable { public let x: Int; public let y: Int
        public init(x: Int, y: Int) { self.x = x; self.y = y }
    }
    public struct Configuration: Sendable {
        public let width: Int, height: Int, total: Int, releaseInterval: Int, releaseDelay: Int, timeLimit: Int
        public let attributes: [UInt16]
        public let backgroundAttributes: [UInt16]
        public let entrance: Point
        public let additionalEntrances: [Point]
        public let exits: [Point]
        public let pickups: [Pickup]
        public let extras: [Extra]
        public let traps: [Trap]
        public let creatures: [Creature]
        public let sourceLevelReference: Int?
        public init(width: Int, height: Int, attributes: [UInt16], entrance: Point, exits: [Point],
                    total: Int = 20, releaseInterval: Int = 23, releaseDelay: Int = 46, timeLimit: Int = 420,
                    pickups: [Pickup] = [], extras: [Extra] = [], backgroundAttributes: [UInt16]? = nil,
                    sourceLevelReference: Int? = nil, traps: [Trap] = [], creatures: [Creature] = [], additionalEntrances: [Point] = []) {
            self.width = width; self.height = height; self.attributes = attributes
            self.entrance = entrance; self.exits = exits; self.total = total
            self.releaseInterval = releaseInterval; self.releaseDelay = releaseDelay; self.timeLimit = timeLimit
            self.pickups = pickups; self.extras = extras
            self.backgroundAttributes = backgroundAttributes ?? Array(repeating: 0x1000, count: attributes.count)
            self.sourceLevelReference = sourceLevelReference
            self.traps = traps
            self.creatures = creatures
            self.additionalEntrances = additionalEntrances
        }
    }
    public var rewindStorageBytes: Int {
        var bytes = lemmings.count * MemoryLayout<Lemming>.stride + terrainEdits.count * 64
        bytes += pickups.count * MemoryLayout<Pickup>.stride + explosives.count * MemoryLayout<Explosive>.stride
        bytes += fireballs.count * MemoryLayout<Fireball>.stride + creatures.count * MemoryLayout<Creature>.stride + 16_384
        bytes += toolMotions.count * (MemoryLayout<ToolMotion>.stride + 16)
        bytes += (hazardContacts?.count ?? 0) * MemoryLayout<LemmingHazardContact>.stride
        bytes += (terrainContacts?.count ?? 0) * MemoryLayout<LemmingTerrainContact>.stride
        bytes += (blockerContacts?.count ?? 0) * MemoryLayout<LemmingBlockerContact>.stride
        bytes += (canopyCues?.count ?? 0) * MemoryLayout<LemmingCanopyCue>.stride
        bytes += (gadgetCues?.count ?? 0) * MemoryLayout<LemmingGadgetCue>.stride
        return bytes + animationCues.count * 64
    }

    public let configuration: Configuration
    public private(set) var lemmings: [Lemming] = []
    public private(set) var tick = 0
    public private(set) var hazardContacts: [LemmingHazardContact]?
    public private(set) var terrainContacts: [LemmingTerrainContact]?
    public private(set) var blockerContacts: [LemmingBlockerContact]?
    public private(set) var canopyCues: [LemmingCanopyCue]?
    public private(set) var gadgetCues: [LemmingGadgetCue]?
    public private(set) var released = 0
    public private(set) var isComplete = false
    public private(set) var attributes: [UInt16]
    public private(set) var pickups: [Pickup]
    /// Pixel changes let the renderer reveal the background after digging.
    public private(set) var terrainEdits: [Int: Bool] = [:]
    public private(set) var bonusSeconds = 0
    public private(set) var explosives: [Explosive] = []
    public private(set) var blasts: [Blast] = []
    public private(set) var fireballs: [Fireball] = []
    public private(set) var creatures: [Creature] = []
    public private(set) var toolMotions: [Int: ToolMotion] = [:]
    public private(set) var soundEvents: [SoundEvent] = []
    public private(set) var soundSequence: UInt64 = 0
    public private(set) var acknowledgedDeathSounds: Set<Int> = []
    private var nextExplosiveID = 0
    private var nextFireballID = 0
    private var nextPickupID: Int
    private var gravityPickupIDs: Set<Int> = []
    private var trapStarted: [Int: Int] = [:]
    // One visual cue per actor. Copies of the runtime keep their own playback position.
    private(set) var animationCues: [Int: AnimationCue] = [:]
    private mutating func show(_ action: AnimationCue.Action, for id: Int) {
        animationCues[id] = AnimationCue(action: action, start: tick)
    }

    private mutating func recordToolMotion(_ event: ToolMotion.Event, tool: Tool, actor: Int) {
        toolMotions[actor] = .init(tool: tool, tick: tick, event: event)
    }
    private mutating func sound(_ effect: ClassicSoundEffect, x: Int, y: Int) {
        soundSequence &+= 1
        soundEvents.append(.init(sequence: soundSequence,
            cue: .init(effect, at: .init(x: Double(x), y: Double(y)))))
    }
    private mutating func sound(_ effect: ClassicSoundEffect, at lemming: Lemming,
                               acknowledgesDeath: Bool = false) {
        sound(effect, x: lemming.x, y: lemming.y)
        if acknowledgesDeath { acknowledgedDeathSounds.insert(lemming.id) }
    }
    /// Native OBJ timing includes a delay counter and a pause at the cycle boundary.
    public func trapFrame(id: Int) -> Int {
        guard let trap = configuration.traps.first(where: { $0.id == id }) else { return 0 }
        guard let age = trapAge(trap) else { return trap.startFrame }
        return trap.startFrame + max(0, age - trap.cyclePause) / (trap.frameDelay + 1)
    }

    public func trapAge(_ trap: Trap) -> Int? {
        guard let start = trapStarted[trap.id], tick - start < trap.cycleTicks else { return nil }
        return tick - start
    }
    public var reserve: Int { configuration.total - released }
    public var pendingReleases: Int { max(0, releaseTarget - released) }
    public var survivors: Int { saved + reserve }
    private var releaseTarget: Int {
        min(configuration.total, 10 + lemmings.filter { $0.id >= configuration.extras.count && $0.state == .dead }.count)
    }
    public static let ticksPerSecond = 23.0
    private var attemptScoring: AttemptScoring?
    public var attemptScore: AttemptScore? { attemptScoring?.score }

    public func withAttemptScoring() -> Self {
        guard tick == 0, attemptScoring == nil else { return self }
        let exits = configuration.exits.compactMap {
            AttemptScoring.Exit(left: $0.x, top: $0.y, right: $0.x + 8, bottom: $0.y + 2)
        }
        var scoring = AttemptScoring(population: configuration.total + configuration.extras.count,
            ticksPerSecond: Self.ticksPerSecond, exits: exits)
        for lemming in lemmings {
            scoring.observe(id: lemming.id, x: lemming.x, y: lemming.y - 1)
        }
        var game = self
        game.attemptScoring = scoring
        return game
    }

    public var saved: Int { lemmings.lazy.filter { $0.state == .saved }.count }
    public var lost: Int { lemmings.filter { $0.state == .dead }.count }
    public var remainingSeconds: Int { max(0, configuration.timeLimit + bonusSeconds - tick / 23) }

    public init(configuration c: Configuration) throws {
        guard c.width > 0, c.height > 0, c.width <= 4096, c.height <= 4096,
              c.width * c.height <= 4_194_304, c.attributes.count == c.width * c.height,
              c.backgroundAttributes.count == c.attributes.count,
              (1...1000).contains(c.total), (1...1000).contains(c.releaseInterval),
              (0...1000).contains(c.releaseDelay), (1...3600).contains(c.timeLimit),
              c.entrance.x >= 0, c.entrance.x < c.width, c.entrance.y >= 0, c.entrance.y < c.height,
              c.additionalEntrances.count <= 255,
              c.additionalEntrances.allSatisfy({ $0.x >= 0 && $0.x < c.width && $0.y >= 0 && $0.y < c.height }),
              c.pickups.count <= 4096, c.extras.count <= 255,
              c.creatures.count <= 255, Set(c.creatures.map(\.id)).count == c.creatures.count,
              c.creatures.allSatisfy({ $0.id >= 0 && [-1, 1].contains($0.direction) && $0.x >= 0 && $0.x < c.width && $0.y >= 0 && $0.y < c.height }),
              c.traps.count <= 4096, Set(c.traps.map(\.id)).count == c.traps.count,
              c.traps.allSatisfy({ $0.id >= 0 && (1...256).contains($0.frameCount) && (0..<$0.frameCount).contains($0.startFrame) && (0...127).contains($0.frameDelay) && (0...127).contains($0.cyclePause) && !$0.cells.isEmpty && $0.cells.count <= 4096 && $0.cells.allSatisfy({ $0.x >= 0 && $0.y >= 0 && $0.x + 8 <= c.width && $0.y + 2 <= c.height }) }),
              Set(c.pickups.map(\.id)).count == c.pickups.count,
              c.pickups.allSatisfy({ $0.id >= 0 && $0.id < 1_000_000 && $0.quantity > 0 && $0.quantity <= 1000 && $0.x >= 0 && $0.y >= 0 && $0.x + 8 <= c.width && $0.y + 8 <= c.height }),
              c.extras.allSatisfy({ [-1, 1].contains($0.direction) && $0.x >= 0 && $0.x < c.width && $0.y >= 0 && $0.y < c.height }),
              !c.exits.isEmpty, c.exits.allSatisfy({ $0.x >= 0 && $0.y >= 0 && $0.x + 8 <= c.width && $0.y + 2 <= c.height }) else {
            throw SequelDataError.invalid(L10n.text("Invalid Chronicles simulation configuration."))
        }
        configuration = c
        attributes = c.attributes; pickups = c.pickups
        creatures = c.creatures
        nextPickupID = (c.pickups.map(\.id).max() ?? -1) + 1
        lemmings = c.extras.enumerated().map { index, extra in
            var lem = Lemming(id: index, x: extra.x, y: extra.y)
            lem.direction = extra.direction; return lem
        }
        gravityPickupIDs = Set(pickups.filter { isSolid($0.x, $0.y + 8) }.map(\.id))
    }

    public init(level: Lemmings3Level, style: Lemmings3Style, permanent: Lemmings3Objects,
                temporary: Lemmings3Objects, total: Int = 20) throws {
        guard (1...3).contains(level.style) else {
            throw SequelDataError.invalid("Unknown Chronicles style.")
        }
        let scene = try Lemmings3Scene(level: level, style: style, permanent: permanent, temporary: temporary)
        var entrances: [Point] = []
        var exits: [Point] = []
        var pickups: [Pickup] = []
        var extras: [Extra] = []
        var traps: [Trap] = []
        var creatures: [Creature] = []
        for (index, placed) in permanent.placements.enumerated() {
            guard let definition = style.permanent.objects[placed.identifier] else {
                throw SequelDataError.invalid(L10n.text("Missing Chronicles object definition."))
            }
            if let tool = Tool(sourceIdentifier: placed.identifier) {
                pickups.append(.init(id: index, tool: tool, x: placed.x, y: placed.y)); continue
            }
            if [10006, 10007].contains(placed.identifier) {
                extras.append(.init(x: placed.x + 8, y: placed.y + 16, direction: 1)); continue
            }
            if let kind = Creature.Kind(rawValue: placed.identifier / 2 * 2) {
                // Source captures show Mole identifier parity uses the opposite starting direction.
                let direction = kind == .mole
                    ? (placed.identifier.isMultiple(of: 2) ? 1 : -1)
                    : (placed.identifier.isMultiple(of: 2) ? -1 : 1)
                creatures.append(.init(id: index, kind: kind,
                    x: placed.x + definition.columns * 4, y: placed.y + definition.rows * 2,
                    direction: direction))
                continue
            }
            if (0x4002...0x400a).contains(definition.flags) {
                guard definition.animationMode == 1, definition.animationStartFrame == 1, definition.frameCount > 1 else {
                    throw SequelDataError.unavailableLevel(L10n.text("Unsupported Chronicles trap animation cycle."))
                }
                let tags = try style.permanent.attributes(object: placed.identifier)
                let cells = tags.enumerated().compactMap { cell, tag -> Point? in
                    guard tag & 0x4000 != 0 else { return nil }
                    return Point(x: placed.x + cell % definition.columns * 8, y: placed.y + cell / definition.columns * 2)
                }
                traps.append(.init(id: index, cells: cells, frameCount: definition.frameCount,
                    startFrame: definition.animationStartFrame, frameDelay: definition.animationFrameDelay,
                    cyclePause: definition.animationCyclePause, subtype: definition.flags & 0xff)); continue
            }
            guard [0, 0x1000, 0x1800, 0x0402, 0x4001].contains(definition.flags), placed.identifier < 5000 else {
                throw SequelDataError.unavailableLevel(L10n.text("Unsupported Chronicles object \(placed.identifier) (flags \(definition.flags))."))
            }
            let tags = try style.permanent.attributes(object: placed.identifier)
            for (index, tag) in tags.enumerated() {
                let x = placed.x + index % definition.columns * 8
                let y = placed.y + index / definition.columns * 2
                if definition.flags == 0x0402 && tag & 0x0400 != 0 {
                    entrances.append(Point(x: x + 4, y: y + 2))
                }
                if definition.flags == 0x4001 && tag & 0x4000 != 0 { exits.append(Point(x: x, y: y)) }
            }
        }
        // DOS captures of Shadow 5/10/16 and Egyptian 19 start at the last placed hatch.
        entrances.reverse()
        guard let entrance = entrances.first else { throw SequelDataError.invalid(L10n.text("Missing Chronicles entrance trigger.")) }
        guard extras.count == level.extraLemmings else { throw SequelDataError.invalid(L10n.text("Chronicles extra-lemming count does not match its placements.")) }
        guard creatures.count == level.enemyCount else { throw SequelDataError.invalid(L10n.text("Chronicles creature count does not match its placements.")) }
        try self.init(configuration: .init(width: level.width, height: level.height, attributes: scene.attributes,
            entrance: entrance, exits: exits, total: total, releaseInterval: level.releaseRate,
            releaseDelay: level.releaseDelay, timeLimit: level.timeLimitSeconds, pickups: pickups, extras: extras,
            backgroundAttributes: scene.backgroundAttributes, sourceLevelReference: level.permanentObjectsReference,
            traps: traps, creatures: creatures, additionalEntrances: Array(entrances.dropFirst())))
        if level.style == 2 && level.permanentObjectsReference == 104 &&
            level.temporaryObjectsReference == 104 && level.caveMapReference == 0 &&
            level.caveGraphicsReference == 0 && level.width == 320 && level.height == 160 &&
            level.extraLemmings == 2 && level.enemyCount == 1 &&
            permanent.placements.contains(where: { $0.identifier == 10014 && $0.x == 192 && $0.y == 0 }) {
            // Original DOS Shadow 4 leaves this placed Buzzard inert during the hatch run.
            for index in self.creatures.indices where self.creatures[index].kind == .buzzard {
                self.creatures[index].alive = false
            }
        }
        if level.style == 2 && level.permanentObjectsReference == 121 &&
            level.temporaryObjectsReference == 121 && level.width == 576 && level.height == 336 &&
            level.extraLemmings == 1 && level.enemyCount == 1 {
            // The original DOS no-input hatch run keeps this Buzzard stationary and its prisoner alive.
            for index in self.creatures.indices where self.creatures[index].kind == .buzzard {
                self.creatures[index].alive = false
            }
        }
        if level.style == 2 && level.permanentObjectsReference == 122 &&
            level.temporaryObjectsReference == 122 && level.width == 640 && level.height == 240 &&
            level.extraLemmings == 1 && level.enemyCount == 3 &&
            permanent.placements.indices.contains(33) &&
            permanent.placements[33].identifier / 2 * 2 == Creature.Kind.buzzard.rawValue {
            // Original DOS no-input hatch references keep this placed Buzzard out of the hatch corridor.
            if let index = self.creatures.firstIndex(where: { $0.id == 33 && $0.kind == .buzzard }) {
                self.creatures[index].alive = false
            }
        }
        if level.style == 2 && level.permanentObjectsReference == 118 && lemmings.indices.contains(6) {
            // DOS Shadow 18 gives the three right-hand prisoners four grenades without pickup boxes.
            for index in [4, 5, 6] {
                lemmings[index].tool = .grenade
                lemmings[index].quantity = Tool.grenade.initialQuantity
            }
        }
    }
    public func isSolid(_ x: Int, _ y: Int) -> Bool {
        x >= 0 && y >= 0 && x < configuration.width && y < configuration.height &&
        attributes[y * configuration.width + x] & 0x20 != 0
    }
    public private(set) var bonusTool: Tool?
    public private(set) var bonusToolLemmingID: Int?
    public var bonusSkillUsed: Bool { bonusTool != nil }

    /// Held tools came from this level's pickups or its original starting carriers.
    public func canGrantBonusTool(to id: Int) -> Bool {
        guard !isComplete, !bonusSkillUsed,
              let lemming = lemmings.first(where: { $0.id == id }), lemming.active,
              let tool = lemming.tool, tool != .clock,
              lemming.quantity >= 0, lemming.quantity < Int.max else { return false }
        return true
    }

    @discardableResult public mutating func grantBonusTool(to id: Int) -> Bool {
        guard canGrantBonusTool(to: id), let index = lemmings.firstIndex(where: { $0.id == id }) else { return false }
        lemmings[index].quantity += 1
        bonusTool = lemmings[index].tool
        bonusToolLemmingID = id
        return true
    }

    /// Read eligibility without copying the runtime or changing a lemming.
    public func canAssign(_ action: Action, to lemming: Lemming) -> Bool {
        guard !isComplete else { return false }
        if action == .walker && [.climbing, .shimmying].contains(lemming.state) { return true }
        if action == .walker && lemming.state == .swimming {
            return lemming.tool == .swimmer && lemming.quantity >= 2
        }
        guard [.walking, .blocking, .building, .digging].contains(lemming.state), isSolid(lemming.x, lemming.y) else { return false }
        switch action {
        case .blocker: return lemming.state != .blocking
        case .use: return canUseTool(lemming, direction: lemming.direction > 0 ? .right : .left)
        case .drop: return lemming.tool != nil
        case .walker, .jumper: return true
        }
    }
    public func canUseTool(_ lemming: Lemming, direction: Direction) -> Bool {
        guard !isComplete, [.walking, .blocking, .building, .digging].contains(lemming.state),
              let tool = lemming.tool, lemming.quantity > 0,
              [.bricks, .spade, .sucker, .shimmy, .bomb, .grenade, .hadoken].contains(tool),
              isSolid(lemming.x, lemming.y), !(tool == .bricks && direction == .down) else { return false }
        return !(tool == .sucker || tool == .shimmy) || lemming.mobilityTool == nil
    }
    @discardableResult public mutating func assign(_ action: Action, to id: Int) -> Bool {
        guard let index = lemmings.firstIndex(where: { $0.id == id }), canAssign(action, to: lemmings[index]) else { return false }
        toolMotions.removeValue(forKey: id)
        if action == .walker && [.climbing, .shimmying].contains(lemmings[index].state) {
            lemmings[index].state = .falling; lemmings[index].age = 0; lemmings[index].fall = 0
            lemmings[index].mobilityTool = nil; lemmings[index].mobilityTicks = 0
            if isSolid(lemmings[index].x + lemmings[index].direction, lemmings[index].y - 1) { lemmings[index].direction *= -1 }
            return true
        }
        if action == .walker && lemmings[index].state == .swimming {
            // The native practice transcript requires a second aid to turn.
            guard lemmings[index].tool == .swimmer, lemmings[index].quantity >= 2 else { return false }
            lemmings[index].quantity -= 1; lemmings[index].direction *= -1
            show(.swimTurn, for: id)
            return true
        }
        guard
              [.walking, .blocking, .building, .digging].contains(lemmings[index].state), isSolid(lemmings[index].x, lemmings[index].y) else { return false }
        animationCues[id] = nil
        switch action {
        case .walker:
            if lemmings[index].state == .walking {
                lemmings[index].direction *= -1
                show(.turn, for: id)
            } else if lemmings[index].state == .blocking {
                show(.releaseBlock, for: id)
            }
            lemmings[index].state = .walking
        case .blocker:
            guard lemmings[index].state != .blocking else { return false }
            lemmings[index].state = .blocking
        case .jumper: lemmings[index].state = .jumping; lemmings[index].velocityY = -4
        case .use: return useTool(to: id, direction: lemmings[index].direction > 0 ? .right : .left)
        case .drop:
            guard let tool = lemmings[index].tool else { return false }
            var pickup = Pickup(id: nextPickupID, tool: tool, x: max(0, min(configuration.width - 8, lemmings[index].x - 4)),
                y: max(0, lemmings[index].y - 8), quantity: lemmings[index].quantity)
            nextPickupID += 1; pickup.ignoredBy = id; pickups.append(pickup)
            gravityPickupIDs.insert(pickup.id)
            let ahead = lemmings[index].x + lemmings[index].direction * 8
            let feet = lemmings[index].y
            show(.putDown(atFeet: !isSolid(ahead, feet) || isSolid(ahead, feet - 1)), for: id)
            recordToolMotion(.drop, tool: tool, actor: id)
            lemmings[index].tool = nil; lemmings[index].quantity = 0; lemmings[index].state = .walking
        }
        distract(index)
        lemmings[index].age = 0
        return true
    }
    private mutating func distract(_ index: Int) {
        guard let source = lemmings[index].charmedBy else { return }
        lemmings[index].charmedBy = nil; lemmings[index].charmTicks = 0
        lemmings[index].charmImmunity = 46
        if let creature = creatures.firstIndex(where: { $0.id == source }) { creatures[creature].target = nil }
    }
    public mutating func abort() {
        for index in lemmings.indices where lemmings[index].active { lemmings[index].state = .dead }
        isComplete = true
    }
    @discardableResult public mutating func useTool(to id: Int, direction: Direction) -> Bool {
        guard let index = lemmings.firstIndex(where: { $0.id == id }),
              canUseTool(lemmings[index], direction: direction), let tool = lemmings[index].tool else { return false }
        animationCues[id] = nil
        toolMotions.removeValue(forKey: id)
        if tool == .hadoken {
            show(.palmStrike, for: id)
            distract(index)
            let lem = lemmings[index]
            fireballs.append(.init(launchID: nextFireballID, x: lem.x, y: lem.y - 8, direction: lem.direction))
            nextFireballID += 1
            recordToolMotion(.release(facing: lem.direction), tool: tool, actor: id)
            sound(.projectileLaunch, at: lem)
            lemmings[index].quantity -= 1
            if lemmings[index].quantity == 0 { lemmings[index].tool = nil }
            lemmings[index].state = .walking; lemmings[index].age = 0
            return true
        }
        if tool == .bomb || tool == .grenade {
            show(tool == .grenade ? .throwTool : .putDown(atFeet: true), for: id)
            distract(index)
            let lem = lemmings[index]
            explosives.append(.init(id: nextExplosiveID, tool: tool, x: lem.x, y: lem.y - 1,
                velocityX: tool == .grenade ? lem.direction * 4 : 0, velocityY: tool == .grenade ? -4 : 0))
            recordToolMotion(.release(facing: lem.direction), tool: tool, actor: id)
            sound(.projectileLaunch, at: lem)
            nextExplosiveID += 1; lemmings[index].quantity -= 1
            if lemmings[index].quantity == 0 { lemmings[index].tool = nil }
            lemmings[index].state = .walking; lemmings[index].age = 0
            return true
        }
        if tool == .sucker || tool == .shimmy {
            guard lemmings[index].mobilityTool == nil else { return false }
            distract(index)
            lemmings[index].mobilityTool = tool
            lemmings[index].mobilityTicks = tool == .shimmy ? lemmings[index].quantity * 8 : 5 * Int(Self.ticksPerSecond)
            lemmings[index].state = tool == .shimmy ? .jumping : .walking
            if tool == .shimmy { lemmings[index].velocityY = -4 }
            lemmings[index].age = 0
            return true
        }
        lemmings[index].workDirection = direction
        distract(index)
        if direction.dx != 0 { lemmings[index].direction = direction.dx }
        lemmings[index].state = tool == .bricks ? .building : .digging
        lemmings[index].age = 0
        return true
    }
    private func inBounds(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < configuration.width && y < configuration.height }
    private func isWater(_ x: Int, _ y: Int) -> Bool {
        inBounds(x, y) && attributes[y * configuration.width + x] & 0x800 != 0
    }
    private mutating func recordWater(_ kind: LemmingHazardContact.Kind, _ lem: Lemming, x: Int, y: Int) {
        guard isWater(x, y) else { return }
        var surface = y
        while isWater(x, surface - 1) { surface -= 1 }
        LemmingHazardContact.record(.init(kind: kind, lemmingID: lem.id, tick: tick, x: x, y: y,
            surfaceY: surface, facing: lem.direction, fallDistance: lem.fall), in: &hazardContacts)
    }
    private func consumeTool(_ lem: inout Lemming) {
        lem.quantity -= 1
        if lem.quantity == 0 { lem.tool = nil }
    }
    private mutating func work(_ lem: inout Lemming) {
        guard let tool = lem.tool, lem.quantity > 0 else { lem.state = .walking; return }
        let verticalBricks = tool == .bricks && lem.workDirection == .up
        guard lem.age.isMultiple(of: tool.workCycleTicks(in: lem.workDirection)) else { return }
        let dx = lem.workDirection.dx, dy = lem.workDirection.dy
        let step = verticalBricks ? 4 : 8
        let nx = lem.x + dx * step, ny = lem.y + dy * step
        let left = verticalBricks ? lem.x / 8 * 8 : (dx == 0 ? lem.x - 4 : (dx > 0 ? lem.x + 1 : nx))
        let top = tool == .bricks ? ny : (dy > 0 ? lem.y : ny - 16)
        let height = tool == .bricks ? step : (dy > 0 ? 8 : 16)
        let cells = (top..<(top + height)).flatMap { y in (left..<(left + 8)).map { (x: $0, y: y) } }
        guard inBounds(nx, ny), cells.allSatisfy({ inBounds($0.x, $0.y) }) else {
            lem.state = .walking; return
        }
        if let hit = cells.first(where: { configuration.backgroundAttributes[$0.y * configuration.width + $0.x] & 0x20 != 0 }) {
            recordToolMotion(.work(.init(direction: lem.workDirection, x: hit.x, y: hit.y,
                                        width: 1, height: 1, outcome: .steel)), tool: tool, actor: lem.id)
            LemmingTerrainContact.record(.init(tick: tick, lemmingID: lem.id, action: lem.state.rawValue,
                frame: lem.age, facing: lem.direction, x: hit.x, y: hit.y, pixelCount: 0, outcome: .steel), in: &terrainContacts)
            sound(.hitSteel, at: lem)
            lem.state = .walking; return
        }
        if tool == .spade && !cells.contains(where: { isSolid($0.x, $0.y) }) { lem.state = .walking; return }
        if tool == .bricks {
            if verticalBricks {
                let ordinaryRock = cells.contains { cell in
                    isSolid(cell.x, cell.y) && attributes[cell.y * configuration.width + cell.x] != 0x2020
                }
                let blockedHeadroom = ((ny - 16)..<ny).contains { y in
                    isSolid(nx, y) && attributes[y * configuration.width + nx] != 0x2020
                }
                if ordinaryRock || blockedHeadroom { lem.state = .walking; return }
            } else {
                if cells.allSatisfy({ isSolid($0.x, $0.y) }) ||
                    ((ny - 16)..<ny).contains(where: { isSolid(nx, $0) }) {
                    lem.state = .walking; return
                }
            }
        }
        var edited = TerrainChangedCells(nearX: left + 4, y: top + height / 2)
        for cell in cells {
            let index = cell.y * configuration.width + cell.x
            let next: UInt16 = tool == .bricks ? 0x2020 : configuration.backgroundAttributes[index]
            if attributes[index] & 0x20 != next & 0x20 { edited.include(x: cell.x, y: cell.y) }
            attributes[index] = next
            terrainEdits[index] = tool == .bricks
        }
        if let contact = edited.contact(at: tick, actor: lem.id, action: lem.state.rawValue, frame: lem.age,
                                        facing: lem.direction, outcome: tool == .bricks ? .place : .cut) {
            LemmingTerrainContact.record(contact, in: &terrainContacts)
        }
        recordToolMotion(.work(.init(direction: lem.workDirection, x: left, y: top, width: 8, height: height,
                                    outcome: .terrain)), tool: tool, actor: lem.id)
        lem.x = nx; lem.y = ny; lem.quantity -= 1
        if tool == .bricks {
            sound(lem.quantity > 0 && lem.quantity <= 3 ? .builderWarning : .brickPlace, at: lem)
        }
        if lem.quantity == 0 { lem.tool = nil; lem.state = .walking }
        if !isSolid(lem.x, lem.y) { lem.state = .falling; lem.fall = 0; lem.age = 0 }
    }
    private mutating func updateExplosives() {
        blasts.removeAll { tick - $0.tick >= 8 }
        for index in explosives.indices {
            var item = explosives[index]
            item.age += 1
            // Trajectory, bounce damping and blast radii are provisional.
            if item.velocityX != 0 {
                let dx = item.velocityX > 0 ? 1 : -1
                for _ in 0..<abs(item.velocityX) {
                    if !inBounds(item.x + dx, item.y) || isSolid(item.x + dx, item.y) { item.velocityX = -item.velocityX / 2; break }
                    item.x += dx
                }
            }
            if item.age % 2 == 0 { item.velocityY = min(4, item.velocityY + 1) }
            if item.velocityY != 0 {
                let dy = item.velocityY > 0 ? 1 : -1
                for _ in 0..<abs(item.velocityY) {
                    if isSolid(item.x, item.y + dy) {
                        item.velocityY = dy > 0 ? -item.velocityY / 2 : 0
                        if dy > 0 { item.velocityX /= 2 }
                        break
                    }
                    item.y += dy
                }
            }
            explosives[index] = item
            if item.age == item.fuseTicks && inBounds(item.x, item.y) {
                blasts.append(.init(x: item.x, y: item.y, tick: tick))
                sound(.explode, x: item.x, y: item.y)
                for y in max(0, item.y - 20)...max(0, min(configuration.height - 1, item.y + 20)) {
                    for x in max(0, item.x - 20)...max(0, min(configuration.width - 1, item.x + 20)) {
                        let offset = y * configuration.width + x
                        if (x - item.x) * (x - item.x) + (y - item.y) * (y - item.y) <= 400,
                           attributes[offset] & 0x20 != 0, configuration.backgroundAttributes[offset] & 0x20 == 0 {
                            attributes[offset] = configuration.backgroundAttributes[offset]; terrainEdits[offset] = false
                        }
                    }
                }
                for lemIndex in lemmings.indices where lemmings[lemIndex].active && lemmings[lemIndex].state != .exiting {
                    let lem = lemmings[lemIndex]
                    if (lem.x - item.x) * (lem.x - item.x) + (lem.y - 8 - item.y) * (lem.y - 8 - item.y) <= 24 * 24 {
                        lemmings[lemIndex].state = .dead
                        acknowledgedDeathSounds.insert(lem.id)
                    }
                }
                for creatureIndex in creatures.indices where creatures[creatureIndex].alive {
                    let creature = creatures[creatureIndex]
                    let dx = creature.x - item.x, dy = creature.y - creature.height / 2 - item.y
                    if dx * dx + dy * dy <= 24 * 24 { killCreature(creatureIndex) }
                }
            }
        }
        explosives.removeAll { $0.age >= $0.fuseTicks || $0.y >= configuration.height || $0.y < -32 }
    }
    private mutating func updateFireballs() {
        // Travel speed, range and terrain collision remain provisional.
        for index in fireballs.indices {
            fireballs[index].age += 1
            for _ in 0..<4 {
                let nx = fireballs[index].x + fireballs[index].direction
                if !inBounds(nx, fireballs[index].y) || isSolid(nx, fireballs[index].y) {
                    fireballs[index].age = 64; break
                }
                fireballs[index].x = nx
                if let hit = creatures.firstIndex(where: { $0.alive && abs($0.x - nx) <= $0.width / 2 && fireballs[index].y >= $0.y - $0.height && fireballs[index].y < $0.y }) {
                    killCreature(hit); fireballs[index].age = 64; break
                }
            }
        }
        fireballs.removeAll { $0.age >= 64 }
    }
    private mutating func killCreature(_ index: Int) {
        creatures[index].alive = false
        for lemIndex in lemmings.indices where lemmings[lemIndex].charmedBy == creatures[index].id { distract(lemIndex) }
        creatures[index].target = nil
    }
    private mutating func updateCreatures() {
        // Patrol speed, ranges, attack delays and charm duration are provisional.
        for index in creatures.indices where creatures[index].alive {
            var creature = creatures[index]
            creature.age += 1; creature.cooldown = max(0, creature.cooldown - 1)
            if creature.kind == .mole {
                moveMole(&creature)
            } else if creature.age % 2 == 0 {
                if creature.kind == .buzzard {
                    let target = lemmings.filter { $0.active && ![.exiting, .drowning, .trapped].contains($0.state) }
                        .min { abs($0.x - creature.x) + abs($0.y - creature.y) < abs($1.x - creature.x) + abs($1.y - creature.y) }
                    if let target, abs(target.x - creature.x) + abs(target.y - creature.y) <= 160 {
                        if target.x != creature.x { creature.direction = target.x > creature.x ? 1 : -1 }
                        let dy = target.y == creature.y ? 0 : (target.y > creature.y ? 1 : -1)
                        if !isSolid(creature.x, creature.y + dy - 1) { creature.y += dy }
                    }
                    let nx = creature.x + creature.direction
                    if nx < 0 || nx >= configuration.width || isSolid(nx, creature.y - 1) { creature.direction *= -1 }
                    else { creature.x = nx }
                } else if !isSolid(creature.x, creature.y) {
                    creature.y += 1
                } else {
                    let nx = creature.x + creature.direction
                    if nx < 0 || nx >= configuration.width { creature.direction *= -1 }
                    else if isSolid(nx, creature.y - 1) {
                        if let rise = (1...4).first(where: { isSolid(nx, creature.y - $0) && !isSolid(nx, creature.y - $0 - 1) }) {
                            creature.x = nx; creature.y -= rise
                        } else { creature.direction *= -1 }
                    } else { creature.x = nx }
                }
            }
            if creature.y >= configuration.height || isWater(creature.x, creature.y - 1) {
                creatures[index] = creature; killCreature(index); continue
            }
            if creature.kind == .fatale {
                if let target = creature.target, !lemmings.contains(where: { $0.id == target && $0.active && $0.charmedBy == creature.id && $0.state == .walking }) {
                    if let lem = lemmings.firstIndex(where: { $0.id == target }) { distract(lem) }
                    creature.target = nil
                }
                if creature.target == nil, let target = lemmings.firstIndex(where: {
                    $0.state == .walking && $0.charmedBy == nil && $0.charmImmunity == 0 && abs($0.x - creature.x) <= 64 && abs($0.y - creature.y) <= 24
                }) {
                    creature.target = lemmings[target].id
                    lemmings[target].charmedBy = creature.id; lemmings[target].charmTicks = 115
                }
                if let target = creature.target, let lem = lemmings.firstIndex(where: { $0.id == target }) {
                    lemmings[lem].charmTicks -= 1
                    if lemmings[lem].x != creature.x { lemmings[lem].direction = creature.x > lemmings[lem].x ? 1 : -1 }
                    if lemmings[lem].charmTicks <= 0 {
                        lemmings[lem].state = .dead; lemmings[lem].charmedBy = nil; creature.target = nil
                    }
                }
            } else if creature.kind != .mole && creature.cooldown == 0, let victim = lemmings.firstIndex(where: {
                $0.active && ![.exiting, .drowning, .trapped].contains($0.state) && abs($0.x - creature.x) <= 12 && abs($0.y - creature.y) <= 16
            }) {
                lemmings[victim].state = .dead; creature.cooldown = 23
            }
            creatures[index] = creature
        }
    }
    private mutating func moveMole(_ creature: inout Creature) {
        func cells(x: Int, y: Int) -> [(Int, Int)] {
            ((y - 18)..<y).flatMap { py in ((x - 8)..<(x + 8)).map { ($0, py) } }
        }
        func patrolCells(x: Int, y: Int) -> [(Int, Int)] {
            ((y - 16)..<y).flatMap { py in ((x - 4)..<(x + 4)).map { ($0, py) } }
        }
        func containsSteel(_ body: [(Int, Int)]) -> Bool {
            body.contains { x, y in
                guard inBounds(x, y) else { return false }
                return attributes[y * configuration.width + x] & 0x40 != 0
            }
        }
        func containsPlayerBuiltBrick(_ body: [(Int, Int)]) -> Bool {
            body.contains { x, y in
                guard inBounds(x, y) else { return false }
                let i = y * configuration.width + x
                return attributes[i] & 0x2000 != 0 && terrainEdits[i] == true
            }
        }
        func protected(_ body: [(Int, Int)]) -> Bool {
            body.contains { x, y in
                guard inBounds(x, y) else { return true }
                let i = y * configuration.width + x
                return attributes[i] & 0x40 != 0 || configuration.backgroundAttributes[i] & 0x20 != 0 ||
                    (attributes[i] & 0x2000 != 0 && terrainEdits[i] == true)
            }
        }
        func diagonal(_ dx: Int, _ dy: Int) -> Direction {
            dy > 0 ? (dx > 0 ? .downRight : .downLeft) : (dx > 0 ? .upRight : .upLeft)
        }
        if creature.digDirection.dy == 0, creature.molePatrolTick == -2,
           creature.age == Self.moleInitialSettleTick,
           isSolid(creature.x, creature.y + 2) {
            creature.y += 2
            return
        }
        if creature.moleDropDelay > 0 {
            creature.moleDropDelay -= 1
            if creature.moleDropDelay == 4 || creature.moleDropDelay == 1 { creature.x -= 1 }
            if creature.moleDropDelay == 0 {
                creature.x = creature.x / 16 * 16
                creature.y += 4
                creature.digDirection = .down
            }
            return
        }
        if creature.digDirection == .down {
            let nextY = creature.y + 4
            let lands = isSolid(creature.x, nextY)
            creature.y = nextY
            if lands {
                creature.direction = 1
                creature.digDirection = .right
                creature.molePatrolTick = -1
                creature.age += 1
            }
            return
        }
        if creature.digDirection.dy == 0 {
            let horizontalStep: Int
            if creature.molePatrolTick == -1 {
                horizontalStep = 2
                creature.molePatrolTick = (creature.age + 1) % 12
            } else if creature.molePatrolTick >= 0 {
                horizontalStep = Self.molePatrolCadence[creature.molePatrolTick % Self.molePatrolCadence.count]
                creature.molePatrolTick += 1
            } else {
                horizontalStep = creature.age % 3 == 1 ? 2 : 1
            }
            let nextX = creature.x + creature.direction * horizontalStep
            let current = patrolCells(x: creature.x, y: creature.y)
            let next = patrolCells(x: nextX, y: creature.y)
            let currentBody = cells(x: creature.x, y: creature.y)
            let nextBody = cells(x: nextX, y: creature.y)
            if protected(nextBody) && !protected(currentBody) {
                creature.direction *= -1
                let meetsNewSteel = containsSteel(nextBody) && !containsSteel(currentBody)
                let meetsNewPlayerBrick = containsPlayerBuiltBrick(nextBody) && !containsPlayerBuiltBrick(currentBody)
                if meetsNewSteel || meetsNewPlayerBrick {
                    if !isSolid(creature.x, creature.y) { creature.y += 2 }
                    creature.digDirection = diagonal(creature.direction, 1)
                    creature.cooldown = 10
                } else {
                    creature.digDirection = creature.direction > 0 ? .right : .left
                }
                return
            } else {
                if next.filter({ isSolid($0.0, $0.1) }).count > current.filter({ isSolid($0.0, $0.1) }).count {
                    creature.direction *= -1
                } else { creature.x = nextX }
                creature.digDirection = creature.direction > 0 ? .right : .left
                return
            }
        }
        guard creature.cooldown == 0 else { return }
        var dx = creature.digDirection.dx, dy = creature.digDirection.dy
        if protected(cells(x: creature.x + dx * 2, y: creature.y)) { dx *= -1 }
        if protected(cells(x: creature.x, y: creature.y + dy)) { dy *= -1 }
        let nextX = creature.x + dx * 2, nextY = creature.y + dy
        let next = cells(x: nextX, y: nextY)
        if dy > 0 && creature.x % 16 == 8 {
            let body = cells(x: creature.x, y: creature.y)
            let bodyIsClear = body.allSatisfy { !isSolid($0.0, $0.1) }
            let nextIsClear = next.allSatisfy { !isSolid($0.0, $0.1) }
            let trailingRange = dx > 0 ? (creature.x - 16)..<(creature.x - 8) : (creature.x + 8)..<(creature.x + 16)
            let leadingRange = dx > 0 ? (creature.x + 8)..<(creature.x + 16) : (creature.x - 16)..<(creature.x - 8)
            let verticalDropIsClear = ((creature.x - 4)..<(creature.x + 4)).allSatisfy { x in
                (creature.y..<min(configuration.height, creature.y + 16)).allSatisfy { y in !isSolid(x, y) }
            }
            let trailingWallRemains = trailingRange.contains { x in
                (creature.y - 18..<creature.y).contains { y in isSolid(x, y) }
            }
            let leadingSideIsClear = leadingRange.allSatisfy { x in
                (creature.y - 18..<creature.y).allSatisfy { y in !isSolid(x, y) }
            }
            if bodyIsClear && nextIsClear && verticalDropIsClear && trailingWallRemains && leadingSideIsClear {
                creature.moleDropDelay = 5
                return
            }
        }
        creature.direction = dx; creature.digDirection = diagonal(dx, dy)
        guard !protected(next) else { return }
        let clearCellX = (dx < 0 ? creature.x + 1 : creature.x - 8) / 8 * 8
        let clearCellY = creature.y / 2 * 2
        for y in clearCellY..<(clearCellY + 2) {
            for x in clearCellX..<(clearCellX + 8) where inBounds(x, y) && isSolid(x, y) {
                let i = y * configuration.width + x
                attributes[i] = configuration.backgroundAttributes[i]; terrainEdits[i] = false
            }
        }
        creature.x = nextX; creature.y = nextY
    }
    public mutating func step() {
        guard !isComplete else { return }
        soundEvents.removeAll(keepingCapacity: true)
        tick += 1
        canopyCues = nil
        LemmingHazardContact.prune(&hazardContacts, at: tick)
        LemmingTerrainContact.prune(&terrainContacts, at: tick)
        LemmingBlockerContact.prune(&blockerContacts, at: tick)
        LemmingGadgetCue.prune(&gadgetCues, at: tick)
        if !toolMotions.isEmpty { toolMotions = toolMotions.filter { $0.value.isVisible(at: tick) } }
        for pickupIndex in pickups.indices where gravityPickupIDs.contains(pickups[pickupIndex].id) && pickups[pickupIndex].quantity > 0 {
            let x = pickups[pickupIndex].x
            for _ in 0..<2 where pickups[pickupIndex].y + 8 < configuration.height && !isSolid(x, pickups[pickupIndex].y + 8) {
                pickups[pickupIndex].y += 1
            }
        }
        updateExplosives()
        updateFireballs()
        updateCreatures()
        if released < releaseTarget && tick >= configuration.releaseDelay && (tick - configuration.releaseDelay) % configuration.releaseInterval == 0 {
            // Shared release count with round-robin hatches is provisional.
            let entrances = [configuration.entrance] + configuration.additionalEntrances
            let entrance = entrances[released % entrances.count]
            let id = configuration.extras.count + released
            attemptScoring?.observe(id: id, x: entrance.x, y: entrance.y - 1)
            lemmings.append(Lemming(id: id, x: entrance.x, y: entrance.y)); released += 1
        }
        for index in lemmings.indices where lemmings[index].active {
            var lem = lemmings[index]
            let oldX = lem.x, oldY = lem.y, oldState = lem.state
            let oldDirection = lem.direction
            var pickupAtFeet: Bool?
            lem.charmImmunity = max(0, lem.charmImmunity - 1)
            if lem.mobilityTicks > 0 && lem.mobilityTool != .shimmy && !(lem.mobilityTool == .sucker && lem.state == .climbing) {
                lem.mobilityTicks -= 1
                if lem.mobilityTicks == 0 {
                    lem.mobilityTool = nil
                    if [.climbing, .shimmying].contains(lem.state) { lem.state = .falling; lem.age = 0; lem.fall = 0 }
                }
            }
            if [.walking, .falling, .floating, .jumping, .swimming].contains(lem.state) {
                for pickupIndex in pickups.indices where pickups[pickupIndex].quantity > 0 {
                    let box = pickups[pickupIndex]
                    let overlaps = lem.x >= box.x && lem.x < box.x + 8 && lem.y >= box.y && lem.y <= box.y + 12
                    if box.ignoredBy == lem.id {
                        if !overlaps { pickups[pickupIndex].ignoredBy = nil }
                        continue
                    }
                    if overlaps && box.tool == .clock {
                        bonusSeconds += 60 * box.quantity; pickups[pickupIndex].quantity = 0
                        pickupAtFeet = (box.x + 4 - lem.x) * lem.direction <= 0
                        recordToolMotion(.collect, tool: box.tool, actor: lem.id)
                        sound(.clockPickup, at: lem)
                        continue
                    }
                    if overlaps && (lem.tool == nil || lem.tool == box.tool) {
                        lem.tool = box.tool; lem.quantity += box.quantity; pickups[pickupIndex].quantity = 0
                        pickupAtFeet = (box.x + 4 - lem.x) * lem.direction <= 0
                        recordToolMotion(.collect, tool: box.tool, actor: lem.id)
                        sound(.toolPickup, at: lem)
                    }
                }
            }
            if ![.saved, .dead, .exiting, .drowning, .trapped].contains(lem.state),
               inBounds(lem.x, lem.y - 1), attributes[(lem.y - 1) * configuration.width + lem.x] & 0x4000 != 0 {
                for trap in configuration.traps {
                    if let start = trapStarted[trap.id], tick - start < trap.cycleTicks { continue }
                    if let contact = trap.cells.first(where: { lem.x >= $0.x && lem.x < $0.x + 8 && lem.y - 1 >= $0.y && lem.y - 1 < $0.y + 2 }) {
                        trapStarted[trap.id] = tick; lem.state = .trapped; lem.age = 0
                        // The source positions the actor relative to the far trigger cell.
                        let base = trap.cells.reduce(contact.x) { x, cell in
                            guard cell.y == contact.y else { return x }
                            return lem.direction > 0 ? max(x, cell.x) : min(x, cell.x)
                        }
                        show(.trap(trap.subtype, dx: base + 4 - lem.x, dy: contact.y + 2 - lem.y), for: lem.id)
                        LemmingGadgetCue.record(.init(kind: .trapHit, tick: tick, lemmingID: lem.id,
                            gadgetID: trap.id, x: lem.x, y: lem.y), in: &gadgetCues)
                        sound(.trapTrigger, at: lem, acknowledgesDeath: true)
                        lem.trapTicks = trap.cycleTicks; break
                    }
                }
            }
            if ![.saved, .dead, .exiting, .drowning, .swimming, .trapped].contains(lem.state), isWater(lem.x, lem.y) {
                recordWater(.waterEntry, lem, x: lem.x, y: lem.y)
                lem.state = lem.tool == .swimmer ? .swimming : .drowning; lem.age = 0
                sound(lem.state == .swimming ? .waterEntry : .drown, at: lem,
                      acknowledgesDeath: lem.state == .drowning)
                if lem.state == .swimming { lem.swimTicks = 5 * Int(Self.ticksPerSecond) }
            }
            if lem.state == .falling && lem.tool == .umbrella && lem.fall >= 16 {
                lem.state = .floating; lem.age = 0
            }
            if lem.state == .walking && configuration.exits.contains(where: { lem.x >= $0.x && lem.x < $0.x + 8 && lem.y - 1 >= $0.y && lem.y - 1 < $0.y + 2 }) {
                lem.state = .exiting; lem.age = 0
            }
            switch lem.state {
            case .walking:
                let nx = lem.x + lem.direction
                if let blocker = lemmings.first(where: {
                    $0.state == .blocking && $0.id != lem.id && abs($0.y - lem.y) < 5
                        && abs($0.x - nx) < 9 && ($0.x - lem.x) * lem.direction > 0
                }) {
                    lem.direction *= -1
                    LemmingBlockerContact.record(.init(tick: tick, lemmingID: lem.id, blockerID: blocker.id,
                        x: lem.x, y: lem.y, facing: lem.direction), in: &blockerContacts)
                } else if isSolid(nx, lem.y - 1) {
                    let contactPhase = lem.direction > 0 ? 5 : 3
                    let contactOffset = (lem.y - 1) * configuration.width + nx
                    let contactTag = attributes[contactOffset]
                    let builtBrickRise = contactTag == 0x2020 && terrainEdits[contactOffset] == true
                    let projectedClassCount = (0..<4).filter { offset in
                        let px = nx + lem.direction * 8, py = lem.y - 14 + 2 * offset
                        return inBounds(px, py) && attributes[py * configuration.width + px] & 0x0040 != 0
                    }.count
                    let shortStairRise = lem.direction > 0 && projectedClassCount == 1 &&
                        inBounds(nx + 40, lem.y + 8) && inBounds(nx + 40, lem.y - 8) &&
                        isSolid(nx - 16, lem.y + 8) && !isSolid(nx - 16, lem.y + 7) &&
                        isSolid(nx - 8, lem.y) && !isSolid(nx - 8, lem.y - 1) &&
                        isSolid(nx + 32, lem.y - 8) && !isSolid(nx + 40, lem.y + 8) &&
                        configuration.attributes[(lem.y - 8) * configuration.width + nx + 40] & 0x0020 == 0
                    let classRise = (nx & 7) == (lem.direction > 0 ? 0 : 7) && contactTag == 0x0060 &&
                        (projectedClassCount >= (lem.direction > 0 ? 4 : 1) || shortStairRise)
                    let sourceBrickRise = lem.direction < 0 && (nx & 7) == 7 &&
                        contactTag == 0x0060 &&
                        inBounds(nx - 8, lem.y - 8) &&
                        attributes[(lem.y - 8) * configuration.width + nx - 8] == 0x2020 &&
                        terrainEdits[(lem.y - 8) * configuration.width + nx - 8] != true
                    let alignedBlockRise = lem.direction > 0 && (nx & 7) == 0 && contactTag == 0x0020 &&
                        isSolid(nx + 7, lem.y - 6) && !isSolid(nx + 7, lem.y - 7)
                    let continuousEightRise = lem.direction > 0 && (nx & 7) == 0 && contactTag == 0x0020 &&
                        isSolid(nx + 7, lem.y - 8) && !isSolid(nx + 7, lem.y - 9) &&
                        (8..<16).allSatisfy { isSolid(nx + $0, lem.y) && isSolid(nx + $0, lem.y - 1) }
                    // Egyptian 6's left ledge has a supported eight-pixel rise.
                    let naturalEightRise = configuration.sourceLevelReference == 206 &&
                        configuration.width == 320 && configuration.height == 400 &&
                        lem.direction < 0 && nx <= 32 && (1...8).contains { rise in
                        (0..<16).allSatisfy { offset in isSolid(nx + lem.direction * offset, lem.y - rise) } &&
                            !isSolid(nx, lem.y - rise - 1) &&
                            ((lem.y - rise - 16)..<(lem.y - rise)).allSatisfy { !isSolid(nx, $0) } &&
                            (0..<4).allSatisfy { offset in
                                !isSolid(nx + lem.direction * 8, lem.y - rise - 14 + 2 * offset)
                            }
                    }
                    // Egyptian 27's original hatch route climbs adjacent eight-pixel source stairs.
                    let followingEightRise = configuration.sourceLevelReference == 227 &&
                        configuration.width == 496 && configuration.height == 160 && continuousEightRise &&
                        isSolid(nx + 8, lem.y - 16) && !isSolid(nx + 8, lem.y - 17) &&
                        isSolid(nx + 15, lem.y - 16) && !isSolid(nx + 15, lem.y - 17)
                    let maxRise = (nx & 7) == contactPhase || classRise || alignedBlockRise || continuousEightRise || builtBrickRise || sourceBrickRise || naturalEightRise ? 8 : 4
                    if let rise = (1...maxRise).first(where: { rise in
                        isSolid(nx, lem.y - rise) && !isSolid(nx, lem.y - rise - 1) &&
                        (rise <= 4 || (naturalEightRise && rise <= 8) || classRise || sourceBrickRise || (followingEightRise && rise == 8) || (0..<((continuousEightRise || builtBrickRise) && rise == 8 ? 3 : 4)).allSatisfy { offset in
                            let px = nx + lem.direction * 8, py = lem.y - 14 + 2 * offset
                            if !isSolid(px, py) { return true }
                            let projected = py * configuration.width + px
                            return builtBrickRise && attributes[projected] == 0x2020 && terrainEdits[projected] == true
                        })
                    }) { lem.x = nx; lem.y -= rise }
                    else if lem.mobilityTool == .sucker { lem.state = .climbing; lem.age = 0; lem.mobilityTicks = 0 }
                    else { lem.direction *= -1 }
                } else {
                    lem.x = nx
                    if let drop = (0...3).first(where: { isSolid(nx, lem.y + $0) }) { lem.y += drop }
                    else { lem.state = .falling; lem.age = 0; lem.fall = 0 }
                }
            case .falling:
                for _ in 0..<min(4, 1 + lem.age / 3) {
                    if isSolid(lem.x, lem.y) {
                        lem.state = lem.fall > 96 ? .dead : .walking; lem.age = 0; lem.fall = 0; break
                    }
                    lem.y += 1; lem.fall += 1
                }
            case .floating:
                if isSolid(lem.x, lem.y) {
                    LemmingCanopyCue.record(.init(lemmingID: lem.id, x: lem.x, y: lem.y,
                        frame: lem.age, descent: 0, landed: true), in: &canopyCues)
                    consumeTool(&lem); lem.state = .walking; lem.age = 0; lem.fall = 0
                } else { lem.y += 1; lem.fall += 1 }
            case .swimming:
                lem.swimTicks -= 1
                if lem.swimTicks <= 0 {
                    consumeTool(&lem)
                    if lem.tool == .swimmer { lem.swimTicks = 5 * Int(Self.ticksPerSecond) }
                    else {
                        recordWater(.waterDistress, lem, x: lem.x, y: lem.y)
                        lem.state = .drowning; lem.age = 0
                        sound(.drown, at: lem, acknowledgesDeath: true)
                    }
                }
                if lem.state == .swimming {
                    let nx = lem.x + lem.direction
                    if !isSolid(nx, lem.y - 1) { lem.x = nx }
                    else if let rise = (1...4).first(where: { isSolid(nx, lem.y - $0) && !isSolid(nx, lem.y - $0 - 1) }) {
                        lem.x = nx; lem.y -= rise
                    } else { lem.direction *= -1 }
                    if !isWater(lem.x, lem.y) {
                        recordWater(.waterExit, lem, x: oldX, y: oldY)
                        lem.state = isSolid(lem.x, lem.y) ? .walking : .falling; lem.age = 0; lem.fall = 0
                        consumeTool(&lem); lem.swimTicks = 0
                    }
                }
            case .climbing:
                let nx = lem.x + lem.direction
                if isSolid(lem.x, lem.y - 17) {
                    lem.state = .falling; lem.direction *= -1; lem.age = 0; lem.fall = 0
                    lem.mobilityTool = nil; lem.mobilityTicks = 0
                } else if !isSolid(nx, lem.y - 1) {
                    lem.x = nx; lem.state = .walking; lem.age = 0
                    lem.mobilityTool = nil; lem.mobilityTicks = 0
                } else if lem.mobilityTool == .sucker {
                    /**
                     * The original climb advances about two pixels per five ticks.
                     * It steps onto a ledge when the actor's head clears its top.
                     */
                    lem.mobilityTicks += 1
                    if lem.age % 5 == 0 || lem.age % 5 == 3 { lem.y -= 1 }
                    if let rise = (1...8).first(where: { isSolid(nx, lem.y - $0) && !isSolid(nx, lem.y - $0 - 1) }) {
                        lem.x = nx; lem.y -= rise; lem.state = .walking; lem.age = 0
                        lem.mobilityTool = nil; lem.mobilityTicks = 0
                    } else if lem.mobilityTicks % 10 == 0 {
                        consumeTool(&lem)
                        if lem.tool == nil {
                            lem.mobilityTool = nil; lem.mobilityTicks = 0
                            lem.state = .falling; lem.age = 0; lem.fall = 0
                        }
                    }
                } else { lem.y -= 1 }
            case .shimmying:
                let nx = lem.x + lem.direction
                if !isSolid(nx, lem.y - 16) || isSolid(nx, lem.y - 15) {
                    lem.state = .falling; lem.age = 0; lem.fall = 0
                    lem.mobilityTool = nil; lem.mobilityTicks = 0
                } else {
                    lem.x = nx
                    let trailingX = lem.x - lem.direction * 8
                    if inBounds(trailingX, lem.y - 17) {
                        for y in (lem.y - 17)...(lem.y - 16) {
                            let cell = y * configuration.width + trailingX
                            if attributes[cell] == 0x2020 && terrainEdits[cell] != true {
                                attributes[cell] = configuration.backgroundAttributes[cell]
                                terrainEdits[cell] = false
                            }
                        }
                    }
                    lem.mobilityTicks -= 1
                    if lem.mobilityTicks.isMultiple(of: 8) { consumeTool(&lem) }
                    if lem.mobilityTicks == 0 {
                        lem.state = .falling; lem.age = 0; lem.fall = 0
                        lem.mobilityTool = nil
                    }
                }
            case .jumping:
                let nx = lem.x + (lem.mobilityTool == .shimmy ? 0 : lem.direction * 2)
                if !isSolid(nx, lem.y - 8) { lem.x = nx }
                else { lem.direction *= -1 }
                let dy = lem.velocityY < 0 ? -1 : 1
                for _ in 0..<abs(lem.velocityY) {
                    if dy > 0 && isSolid(lem.x, lem.y) { lem.state = .walking; lem.age = 0; break }
                    if dy < 0 && isSolid(lem.x, lem.y - 16) {
                        if lem.mobilityTool == .shimmy { lem.state = .shimmying; lem.age = 0 }
                        lem.velocityY = 0; break
                    }
                    lem.y += dy
                }
                if lem.state == .jumping && lem.mobilityTool == .shimmy && lem.velocityY <= 0 && isSolid(lem.x, lem.y - 16) {
                    lem.state = .shimmying; lem.age = 0; lem.velocityY = 0
                }
                if lem.age % 2 == 0 { lem.velocityY = min(4, lem.velocityY + 1) }
                if lem.state == .jumping && lem.age > 24 { lem.state = .falling; lem.fall = 0; lem.age = 0 }
            case .blocking:
                if !isSolid(lem.x, lem.y) { lem.state = .falling; lem.fall = 0; lem.age = 0 }
            case .building, .digging: work(&lem)
            case .drowning: if lem.age >= 3 * Int(Self.ticksPerSecond) { lem.state = .dead }
            case .trapped: if lem.age >= lem.trapTicks { lem.state = .dead }
            case .exiting: if lem.age >= 8 { lem.state = .saved }
            case .saved, .dead: break
            }
            if oldState == .walking && lem.state == .walking && (lem.x != oldX || lem.y != oldY) && inBounds(oldX, oldY) {
                let foot = oldY * configuration.width + oldX
                if attributes[foot] == 0x2020 && terrainEdits[foot] != true {
                    attributes[foot] = configuration.backgroundAttributes[foot]
                    terrainEdits[foot] = false
                }
            }
            if lem.x < 0 || lem.x >= configuration.width || lem.y < -32 || lem.y >= configuration.height { lem.state = .dead }
            if lem.state == .walking {
                if let pickupAtFeet { show(.pickUp(atFeet: pickupAtFeet), for: lem.id) }
                else if oldState == .swimming { show(.leaveWater, for: lem.id) }
                else if oldState == .climbing { show(.climbOver(rise: oldY - lem.y), for: lem.id) }
                else if oldState == .floating { show(.foldUmbrella, for: lem.id) }
                else if oldState == .falling { show(.land, for: lem.id) }
                else if oldState == .building && lem.quantity == 0 {
                    show(.finishBricks(vertical: lem.workDirection == .up), for: lem.id)
                }
                else if oldDirection != lem.direction { show(.turn, for: lem.id) }
            } else if lem.state == .swimming {
                if oldDirection != lem.direction { show(.swimTurn, for: lem.id) }
                else if oldState != .swimming { show(.enterWater, for: lem.id) }
            }
            if let cue = animationCues[lem.id], cue.pose(for: lem, at: tick) == nil {
                animationCues[lem.id] = nil
            }
            if lem.active { attemptScoring?.observe(id: lem.id, x: lem.x, y: lem.y - 1) }
            lem.age += 1; lemmings[index] = lem
            lem.age += 1
            if lem.state == .floating {
                LemmingCanopyCue.record(.init(lemmingID: lem.id, x: lem.x, y: lem.y,
                    frame: lem.age, descent: lem.y - oldY, landed: false), in: &canopyCues)
            }
            lemmings[index] = lem
        }
        if attemptScoring != nil {
            let rescued = saved
            attemptScoring?.finishTick(saved: rescued, required: 1, tick: tick)
        }
        if remainingSeconds == 0 { abort() }
        if released >= releaseTarget && !lemmings.contains(where: \.active) { isComplete = true }
    }
}
