import Foundation
import LemmingsAppCore
import NxlvKit

/// Loads user-selected DOS data once and creates sessions from the authored order.
public final class ClassicMobileLibrary: MobileGameLibrary {
    public let directory: URL
    public let dataSet: ClassicDataSet
    public let levels: [MobileLevelSummary]
    public let isStarter: Bool
    public var displayName: String { isStarter ? GameStarterContent.displayName : dataSet.name }

    private let assets: ClassicMainDATAssets?
    private var grounds: [Int: ClassicGroundSet] = [:]
    private var specials: [Int: ClassicSpecialGraphic] = [:]

    public init(directory: URL) throws {
        self.directory = directory
        isStarter = GameStarterContent.isStarter(directory: directory)
        if isStarter {
            dataSet = try GameStarterContent.dataSet(in: directory)
            assets = nil
        } else {
            dataSet = try ClassicDataSet.detect(directory: directory)
            assets = try ClassicMainDATAssets.load(from: directory)
        }
        let packName = isStarter ? GameStarterContent.displayName : dataSet.name
        let origin: MobileLevelSummary.Origin = isStarter ? .unspecified : .official
        levels = dataSet.campaign.levels.enumerated().map { index, item in
            MobileLevelSummary(
                index: index,
                rank: item.rank,
                number: item.number,
                title: item.level.title, origin: origin, packName: packName
            )
        }
    }

    /**
     * Opens only the pinned authored levels when the player has no original data.
     */
    public static func authoredStarter(in resourceURL: URL? = GameResources.resourceURL) throws -> ClassicMobileLibrary? {
        guard let directory = GameStarterContent.directory(in: resourceURL) else { return nil }
        return try ClassicMobileLibrary(directory: directory)
    }

    public func canSkipLevel(at index: Int) -> Bool {
        levels.indices.contains(index) && levels.indices.contains(index + 1)
    }
    public func prepareLevelSkip(at index: Int) throws -> () throws -> Void {
        guard canSkipLevel(at: index) else { throw MobileSessionError.changedLevel }
        return {}
    }

    public func checkpointLevelIdentifier(at index: Int) throws -> String? {
        guard dataSet.campaign.levels.indices.contains(index) else { throw MobileSessionError.changedLevel }
        let entry = dataSet.campaign.levels[index]
        let source = isStarter ? GameStarterContent.identifier : dataSet.identifierKey
        return "\(source)/\(entry.rank)/\(entry.number)"
    }

    private lazy var sourceVerification: LevelContentStatus = {
        let shipped = LevelVerificationPolicy.isShippedClassic(directory: directory, title: dataSet.title)
        return LevelVerificationPolicy.classic(isShipped: shipped,
            canonicalAlias: shipped ? nil : ClassicSourceIdentity.canonicalAlias(for: dataSet, directory: directory))
    }()
    public func verificationStatus(at index: Int) -> LevelContentStatus? {
        levels.indices.contains(index) ? sourceVerification : nil
    }

    public func loadForumDaily(calendar: ClassicForumChallengeCalendar, day: Int) throws -> MobileLevelContent {
        guard !isStarter, let event = calendar.scheduledEvent(onUTC: day),
              let sourceTitle = event.entry.sourceTitle, dataSet.title == sourceTitle,
              let index = levels.firstIndex(where: { $0.rank == event.entry.rank && $0.number == event.entry.number })
        else { throw MobileSessionError.changedLevel }
        let content = try loadLevel(at: index)
        guard let classic = content.session as? ClassicMobileSession else { throw MobileSessionError.changedLevel }
        return .init(summary: .init(index: index, rank: event.entry.rank, number: event.entry.number,
            title: content.summary.title, origin: .unspecified, packName: L10n.text("Daily Challenge")),
            session: try classic.forumAttempt(calendar: calendar, day: day))
    }

    public func loadLevel(at index: Int) throws -> MobileLevelContent {
        try Task.checkCancellation()
        guard dataSet.campaign.levels.indices.contains(index) else {
            throw MobileSessionError.changedLevel
        }
        let entry = dataSet.campaign.levels[index]
        let level = entry.level
        let ground: ClassicGroundSet
        if let cached = grounds[level.groundStyle] {
            ground = cached
        } else {
            let loaded = try ClassicGroundSet.load(style: level.groundStyle, from: directory)
            grounds[level.groundStyle] = loaded
            ground = loaded
        }
        let special: ClassicSpecialGraphic?
        if level.specialStyle == 0 {
            special = nil
        } else if let cached = specials[level.specialStyle] {
            special = cached
        } else {
            let loaded = try ClassicSpecialGraphic.load(index: level.specialStyle - 1, from: directory)
            specials[level.specialStyle] = loaded
            special = loaded
        }
        return try ClassicMobileSession.makeContent(
            summary: levels[index], level: level, ground: ground, special: special, assets: assets,
            mechanics: ClassicDOSMechanics(title: dataSet.title, rank: entry.rank),
            objectSemantics: .dos,
            levelIdentifier: try checkpointLevelIdentifier(at: index)!,
            levelIndex: index, artworkFamily: ClassicMobileSession.family(for: dataSet.title))
    }
}

public final class ClassicMobileSession: MobileGameSession {
    public var familiarNamesStore: FamiliarNamesStore? = .shared
    private struct Checkpoint: Codable, Sendable {
        var version = 2
        let initialStateHash: String
        let simulation: ClassicDOSSimulation
        let beforeEndRun: ClassicDOSSimulation?
        var nukeCount: Int? = nil
        var rewindCount: Int? = nil
        var undoCount: Int? = nil
        var usedRewind: Bool? = nil
        var history: ClassicDOSRewind? = nil
        var beforeEndRunHistory: ClassicDOSRewind? = nil
        var replayInitial: ClassicDOSSimulation? = nil
        var bonusSkillID: String? = nil
    }

    public let engineIdentifier = "classic-dos"
    public let engineFingerprint = "classic-dos-mobile-v1"
    public let levelIdentifier: String
    public let levelIndex: Int
    public let levelFingerprint: String
    public let levelSize: MobileSize
    public let initialCameraOrigin: MobilePoint
    public let ticksPerSecond = Double(ClassicDOSRules.ticksPerSecond)

    private let initialStateHash: String
    private let renderedLevel: ClassicRenderedLevel?
    private lazy var dioramaArtwork = renderedLevel.map { [UInt8]($0.rgba) } ?? []
    private let authoredLevel: ClassicLevel?
    private let ground: ClassicGroundSet?
    private let artworkFamily: String?
    private let artworkMatch: ClassicMacPieceMatch?
    private let artworkRoot: URL?
    private var nativeArtwork: ClassicMacArtwork?
    private var nativeScene: ClassicMacScene?
    private let terrainLease = RuntimePixelCacheLease()
    private var terrainFrame: Data?
    private var cachedPanelFrame: MobilePixelFrame?
    public var needsArtworkProvider: Bool { assets == nil }
    public var artworkProvider: (any ClassicMobileArtworkProvider)? {
        didSet { cachedRender = nil; terrainFrame = nil; spriteFrames.removeAll(); ghostFrames.removeAll() }
    }
    public var renderScale: Double {
        if let artworkProvider, artworkProvider.isEnabled { return Double(artworkProvider.renderScale) }
        return nativeScene == nil ? 1 : 2
    }
    public var spriteActorIDs: [Int] { simulation.lemmings.compactMap { $0.isActive ? $0.id : nil } }
    public var activeLemmingCount: Int { simulation.activeCount }
    public var minimapActorPoints: [MobilePoint] {
        simulation.lemmings.compactMap { lemming in
            guard lemming.isActive else { return nil }
            return .init(x: Double(lemming.foot.x), y: Double(lemming.foot.y))
        }
    }
    public var bombCountdowns: [MobileBombCountdown] {
        simulation.lemmings.filter(\.isActive).compactMap { lemming in
            guard let ticks = lemming.bomberCountdown else { return nil }
            if let artworkProvider, artworkProvider.isEnabled,
               let sprite = spriteHighlight(lemming) {
                return .init(id: lemming.id, seconds: max(1, (ticks + ClassicDOSRules.ticksPerSecond - 1) / ClassicDOSRules.ticksPerSecond),
                    anchor: .init(x: sprite.rect.x + sprite.rect.width / 2, y: sprite.rect.y), nukeActive: simulation.isNuking)
            }
            guard let assets else { return nil }
            let pose = Self.pose(for: lemming.action)
            let direction: ClassicSpriteDirection = lemming.direction == .left ? .left : .right
            guard let animation = assets.animation(for: pose, direction: direction)
                ?? assets.animation(for: pose, direction: .none), !animation.frames.isEmpty else { return nil }
            let anchor: MobilePoint
            if nativeScene != nil, let sprite = nativeArtwork?.lemming(pose: pose,
                left: lemming.direction == .left, tick: lemming.animationFrame) {
                anchor = .init(x: Double(lemming.foot.x + animation.offsetX) + Double(sprite.x) / 2 + Double(sprite.width) / 4,
                    y: Double(lemming.foot.y + animation.offsetY) + Double(sprite.y) / 2)
            } else {
                let sprite = animation.frames[abs(lemming.animationFrame) % animation.frames.count]
                anchor = .init(x: Double(lemming.foot.x + animation.offsetX) + Double(sprite.width) / 2,
                    y: Double(lemming.foot.y + animation.offsetY))
            }
            return .init(id: lemming.id,
                seconds: max(1, (ticks + ClassicDOSRules.ticksPerSecond - 1) / ClassicDOSRules.ticksPerSecond), anchor: anchor, nukeActive: simulation.isNuking)
        }
    }
    public var explosions: [MobileExplosion] {
        simulation.lemmings.filter { $0.action == .exploding && $0.animationFrame < ExplosionPixelSpray.lifetime }
            .map { lemming in
                let burst = PixelExplosion(id: lemming.id, birthTick: simulation.tickCount - lemming.animationFrame,
                    x: lemming.foot.x, y: lemming.foot.y - 6)
                guard lemming.animationFrame < 2, let sprite = spriteHighlight(lemming) else {
                    return MobileExplosion(burst, at: simulation.tickCount)
                }
                return .init(id: burst.id, birthTick: burst.birthTick, rect: sprite.rect,
                    phase: lemming.animationFrame, sprayOrigin: .init(x: Double(burst.x), y: Double(burst.y)))
            }
    }
    public var allNukeExplosionsPlayed: Bool { simulation.lemmings.allSatisfy { !$0.isActive || $0.action == .exploding || $0.action == .exiting } }
    public var nukeRemainingTicks: Int? { simulation.lemmings.lazy.filter(\.isActive).compactMap(\.bomberCountdown).min() }
    private let assets: ClassicMainDATAssets?
    private let palette: [ClassicRGBColor]
    private struct ForumContext {
        let calendar: ClassicForumChallengeCalendar
        let pristine: ClassicDOSSimulation
        let day: Int
        var attemptID: UUID
    }
    private var forum: ForumContext?
    public var forumEvent: ClassicForumChallengeEvent? { forum.flatMap { $0.calendar.scheduledEvent(onUTC: $0.day) } }
    private var history: ClassicDOSRewind
    private var simulation: ClassicDOSSimulation { history.simulation }
    private var beforeEndRun: ClassicDOSRewind?
    private let levelInitial: ClassicDOSSimulation
    private var replayInitial: ClassicDOSSimulation
    private var soundCues: [PositionedSoundCue] = []
    private var playbackSkillHistory: [MobileReplaySkillUse] = []
    private var playbackAssignedSkills: [String: Int] = [:]
    private var playbackReplay: ClassicDOSReplay?
    public private(set) var replayMoveNavigation = ReplayMoveNavigation(ticks: [])
    private var playbackEvents: [Int: [ClassicDOSReplayEvent]] = [:]
    private var playbackEndTick: Int?
    public private(set) var nukeCount = 0
    public private(set) var rewindCount = 0
    public private(set) var undoCount = 0
    public private(set) var usedRewind = false
    public private(set) var bonusSkillID: String?
    public var existingLevelSkills: Set<String> {
        Set(levelInitial.configuration.initialSkills.filter { $0.value > 0 }.map { $0.key.rawValue })
    }
    public var extraSkillChoices: [MobileExtraSkillChoice] {
        guard forum == nil, !isReadOnly, bonusSkillID == nil else { return [] }
        return ClassicSkill.allCases.enumerated().compactMap { index, skill in
            guard history.canGrantBonusSkill(skill) else { return nil }
            return .init(skillID: skill.rawValue, title: SkillVocabulary.title(skill.rawValue), control: index)
        }
    }
    @discardableResult public func grantExtraSkill(_ choice: MobileExtraSkillChoice) -> Bool {
        guard extraSkillChoices.contains(choice), ClassicSkill.allCases.indices.contains(choice.control),
              history.grantBonusSkill(ClassicSkill.allCases[choice.control]) else { return false }
        bonusSkillID = choice.skillID
        cachedRender = nil; cachedPanelFrame = nil
        return true
    }
    @discardableResult public func retainExtraSkillUse(_ skillID: String) -> Bool {
        guard forum == nil, !isReadOnly, existingLevelSkills.contains(skillID), bonusSkillID == nil || bonusSkillID == skillID else { return false }
        bonusSkillID = skillID
        return true
    }
    private var settings: ClassicSettings?
    public private(set) var selectionSprite: MobileSpriteHighlight?
    public func spriteHighlight(for actor: Int) -> MobileSpriteHighlight? {
        simulation.lemmings.first(where: { $0.id == actor && Self.canHighlight($0) }).flatMap(spriteHighlight)
    }
    public var rescueSprites: [MobileSpriteHighlight] {
        guard settings?.hdEffectsEnabled == true, settings?.reduceFlashes != true,
              RescueCelebration.isSecured(saved: simulation.savedCount, required: simulation.effectiveRequiredToSave,
                  isComplete: isSimulationComplete, didWin: simulation.didWin) else { return [] }
        return simulation.lemmings.filter(Self.canHighlight).compactMap(spriteHighlight)
    }
    public private(set) var assignmentSprite: MobileSpriteHighlight?
    public var assignmentProgress: Double? {
        guard let tick = assignmentTick else { return nil }
        let value = Double(simulation.tickCount - tick) / ticksPerSecond / 0.22
        return (0..<1).contains(value) ? value : nil
    }
    private var assignmentID: Int?
    private var assignmentTick: Int?
    public var assignedSkillCount: Int {
        if isReadOnly { return playbackAssignedSkills.values.reduce(0, +) }
        return history.appliedCommands.filter { if case .assign = $0.action { return true }; return false }.count
    }
    public var replaySkillUses: [MobileReplaySkillUse] {
        guard isReadOnly else { return [] }
        return Array(playbackSkillHistory.suffix(3))
    }
    public var assignedSkills: [String: Int] {
        if isReadOnly { return playbackAssignedSkills }
        var counts: [String: Int] = [:]
        for command in history.appliedCommands {
            if case let .assign(_, skill) = command.action { counts[skill.rawValue, default: 0] += 1 }
        }
        return counts
    }
    public var entrancePoint: MobilePoint {
        let point = replayInitial.configuration.entrances.first
        return point.map { MobilePoint(x: Double($0.x), y: Double($0.y)) } ?? initialCameraOrigin
    }
    public var goalPoint: MobilePoint {
        guard let trigger = replayInitial.configuration.triggers.first(where: { $0.effect == .exit }) else {
            return MobilePoint(x: levelSize.width, y: levelSize.height / 2)
        }
        return MobilePoint(x: Double((trigger.bounds.x1 + trigger.bounds.x2) / 2), y: Double((trigger.bounds.y1 + trigger.bounds.y2) / 2))
    }
    public var finalSimulation: ClassicDOSSimulation { simulation }
    public var initialSimulation: ClassicDOSSimulation { levelInitial }
    public var supportsRewind: Bool { simulation.challengeRules?.noRewind != true }
    public var isReadOnly: Bool { playbackReplay != nil }
    public var replayEndTick: Int? { playbackEndTick }

    /// Renders a level, starts its simulation and wraps both in a session.
    ///
    /// Every Classic-engine library goes through here, so official releases and
    /// fan packs share one construction path.
    public static func makeContent(
        summary: MobileLevelSummary,
        level: ClassicLevel,
        ground: ClassicGroundSet,
        special: ClassicSpecialGraphic?,
        assets: ClassicMainDATAssets?,
        mechanics: ClassicDOSMechanics,
        objectSemantics: ClassicObjectSemantics,
        clock: ClassicDOSClock = .dos,
        levelIdentifier: String,
        levelIndex: Int,
        artworkFamily: String? = nil, artworkMatch: ClassicMacPieceMatch? = nil
    ) throws -> MobileLevelContent {
        try Task.checkCancellation()
        let rendered = try ClassicLevelRenderer.render(
            level, groundSet: ground, specialGraphic: special, objectSemantics: objectSemantics)
        try Task.checkCancellation()
        let simulation: ClassicDOSSimulation
        if let assets {
            simulation = try ClassicDOSSimulation(
                level: level, renderedLevel: rendered, mainDATAssets: assets, mechanics: mechanics, clock: clock)
        } else {
            simulation = try ClassicDOSSimulation(
                level: level, renderedLevel: rendered, mechanics: mechanics, clock: clock)
        }
        try Task.checkCancellation()
        let palette = try ClassicLemmingPalette.inLevelVGA(terrainPalette: ground.terrainPalette)
        return MobileLevelContent(
            summary: summary,
            session: ClassicMobileSession(
                simulation: simulation,
                renderedLevel: rendered,
                assets: assets,
                palette: palette,
                levelIdentifier: levelIdentifier,
                levelIndex: levelIndex,
                startX: level.startX, authoredLevel: level, ground: ground,
                artworkFamily: artworkFamily, artworkMatch: artworkMatch))
    }

    public init(
        simulation: ClassicDOSSimulation,
        renderedLevel: ClassicRenderedLevel? = nil,
        assets: ClassicMainDATAssets? = nil,
        palette: [ClassicRGBColor] = [],
        levelIdentifier: String,
        levelIndex: Int,
        startX: Int = 0,
        authoredLevel: ClassicLevel? = nil, ground: ClassicGroundSet? = nil,
        artworkFamily: String? = nil, artworkMatch: ClassicMacPieceMatch? = nil, artworkRoot: URL? = GameResources.resourceURL
    ) {
        self.authoredLevel = authoredLevel
        self.ground = ground
        self.artworkFamily = artworkFamily
        self.artworkMatch = artworkMatch
        self.artworkRoot = artworkRoot
        initialCameraOrigin = MobilePoint(x: Double(startX), y: 0)
        let simulation = simulation.withAttemptScoring()
        history = ClassicDOSRewind(simulation: simulation)
        levelInitial = simulation
        replayInitial = simulation
        self.renderedLevel = renderedLevel
        self.assets = assets
        self.palette = palette
        self.levelIdentifier = levelIdentifier
        self.levelIndex = levelIndex
        initialStateHash = ClassicDOSReplayRecorder.stateHash(of: simulation)
        levelFingerprint = simulation.levelSourceFingerprint
        levelSize = MobileSize(
            width: Double(renderedLevel?.width ?? simulation.terrain.width),
            height: Double(renderedLevel?.height ?? simulation.terrain.height)
        )
    }

    public var dioramaTerrain: MobileDioramaTerrain? {
        let builtInStyle: Int? = authoredLevel.flatMap { level in
            guard level.specialStyle == 0 else { return nil }
            if let artworkMatch {
                guard level.terrain.allSatisfy({ artworkMatch.terrain.contains($0.id) }) else { return nil }
            } else if artworkFamily == nil, !levelIdentifier.hasPrefix("vision/workshop/") {
                return nil
            }
            return level.groundStyle
        }
        return .init(width: simulation.terrain.width, height: simulation.terrain.height,
                     solid: simulation.terrain.renderingSolidMask, initialSolid: levelInitial.terrain.renderingSolidMask,
                     steel: [UInt8](simulation.terrain.steelMask), style: builtInStyle, artwork: dioramaArtwork)
    }

    public var dioramaHazardContacts: [LemmingHazardContact] { simulation.hazardContacts ?? [] }
    public var dioramaTerrainContacts: [LemmingTerrainContact] { simulation.terrainContacts ?? [] }
    public var dioramaGadgetCues: [LemmingGadgetCue] { simulation.gadgetCues ?? [] }
    public var dioramaDynamics: MobileDioramaDynamics { .classic(simulation) }

    public var dioramaActors: [MobileDioramaActor] {
        let blockerContacts = MobileDioramaBlocker.byActor(simulation.blockerContacts, at: simulation.tickCount)
        let canopies = MobileDioramaCanopy.byActor(simulation.canopyCues)
        return simulation.lemmings.filter(\.isActive).map { actor in
            let openingCanopy = actor.action == .floating && actor.animationFrame < 4
            return .init(id: actor.id, foot: .init(x: Double(actor.foot.x), y: Double(actor.foot.y)),
                         direction: actor.direction == .left ? -1 : 1,
                         action: openingCanopy ? ClassicLemmingPose.umbrellaOpening.rawValue : actor.action.rawValue,
                         animationFrame: actor.animationFrame, fallDistance: actor.fallDistance,
                         isVisible: actor.action != .exploding || actor.animationFrame < ClassicDOSRules.bombReleaseFrame,
                         traversal: .classic(actor, in: simulation.terrain), charge: .classic(actor, in: simulation.terrain),
                         jump: .classic(actor, in: simulation.terrain), blocker: blockerContacts[actor.id],
                         canopy: .init(kind: .classic, action: actor.action.rawValue, frame: actor.floatProgramFrame,
                                       x: actor.foot.x, y: actor.foot.y, cue: canopies[actor.id]),
                         passivePackColours: Self.backpackPalette(for: actor, pose: Self.pose(for: actor.action))
                            .map { [$0.base] } ?? [])
        }
    }

    public var dioramaProps: [MobileDioramaProp] {
        let tick = simulation.tickCount
        let trapHits = Set(dioramaGadgetCues.lazy.filter { $0.tick == tick }.map(\.gadgetID))
        let triggers = simulation.configuration.triggers
        let hazards: [MobileDioramaProp] = triggers.enumerated().compactMap { index, trigger in
            let kind: MobileDioramaProp.Kind
            let motion: MobileDioramaProp.Motion
            switch trigger.effect {
            case .water: kind = .water; motion = .still
            case .fire: kind = .fire; motion = .still
            case .triggeredTrap where renderedLevel == nil:
                kind = .trap
                motion = .trap(.classic(trigger, cooldown: simulation.objectCooldown(at: index),
                                         hitThisTick: trapHits.contains(trigger.id)))
            default: return nil
            }
            let bounds = trigger.bounds
            return .init(kind, x: bounds.x1, y: bounds.y1, width: bounds.x2 - bounds.x1, height: bounds.y2 - bounds.y1,
                         motion: motion)
        }
        guard let renderedLevel else { return hazards }
        let interactive = renderedLevel.objects.filter {
            $0.placement.slot < renderedLevel.interactiveObjectSlotLimit && $0.graphic.triggerEffect != 0
        }
        let placements = interactive.enumerated().compactMap { index, object -> MobileDioramaProp? in
            let kind: MobileDioramaProp.Kind
            switch ClassicDOSObjectEffect(rawValue: object.graphic.triggerEffect) {
            case .exit: kind = .exit
            case .triggeredTrap: kind = .trap
            case .oneWayLeft: kind = .oneWayLeft
            case .oneWayRight: kind = .oneWayRight
            default: return nil
            }
            let trigger = triggers.indices.contains(index) ? triggers[index] : nil
            let contact: MobileRect? = kind == .exit || kind == .trap ? trigger.map {
                .init(x: Double($0.bounds.x1), y: Double($0.bounds.y1),
                      width: Double($0.bounds.x2 - $0.bounds.x1), height: Double($0.bounds.y2 - $0.bounds.y1))
            } : nil
            let motion: MobileDioramaProp.Motion
            if kind == .trap, let trigger {
                motion = .trap(.classic(trigger, cooldown: simulation.objectCooldown(at: index),
                                         hitThisTick: trapHits.contains(trigger.id)))
            } else { motion = .still }
            return .init(kind, x: object.placement.x, y: object.placement.y,
                         width: object.graphic.width, height: object.graphic.height, contact: contact, motion: motion)
        }
        let openTick = ClassicDOSRules.entranceOpenTick
        return placements + hazards + simulation.configuration.entrances.map {
            .init(.hatch, x: $0.x - 14, y: $0.y - 13, width: 28, height: 13,
                  hatchOpening: openTick..<(openTick + min(6, ClassicDOSRules.firstReleaseCountdown - 1)))
        }
    }

    public var isSimulationComplete: Bool {
        simulation.isComplete || (isReadOnly && playbackEndTick.map { simulation.tickCount >= $0 } == true)
    }

    public var maximumHUDSeconds: Int? { levelInitial.remainingTimeSeconds }

    public var snapshot: MobileGameSnapshot {
        MobileGameSnapshot(
            tick: simulation.tickCount,
            released: simulation.releasedCount,
            total: simulation.configuration.totalLemmings,
            saved: simulation.savedCount,
            required: simulation.effectiveRequiredToSave,
            remainingSeconds: simulation.remainingTimeSeconds,
            releaseRate: simulation.releaseRate,
            releaseRateLimit: simulation.challengeRules?.fixedReleaseRate == nil ? nil : .locked,
            isComplete: simulation.isComplete || (isReadOnly && playbackEndTick.map { simulation.tickCount >= $0 } == true),
            didWin: simulation.didWin,
            isEndingRun: simulation.isNuking,
            skills: ClassicSkill.allCases.map {
                MobileSkillState(name: $0.rawValue.capitalized, count: simulation.challengeRemainingSkillCount($0))
            },
            attemptScore: forum == nil ? simulation.attemptScore : nil
        )
    }

    public var panelFrame: MobilePixelFrame? {
        if artworkProvider?.isEnabled == true { return nil }
        if let cachedPanelFrame { return cachedPanelFrame }
        guard let panel = assets?.panel else { return nil }
        cachedPanelFrame = try? MobilePixelFrame(
            width: panel.width,
            height: panel.height,
            rgba: panel.rgba(using: ClassicLemmingPalette.panelVGA)
        )
        return cachedPanelFrame
    }

    public func tick() {
        cachedRender = nil
        let erasureRevision = simulation.terrain.visualErasureRevision
        if isReadOnly {
            let next = simulation.tickCount + 1
            for event in playbackEvents[next] ?? [] where event.afterTick != true {
                if case .assign = event.action { continue }
                applyReplayAction(event.action)
            }
            let events = history.tick()
            invalidateTerrain(for: events, previousErasureRevision: erasureRevision)
            for event in events {
                if case let .skillAssigned(_, skill) = event {
                    recordReplaySkill(skill)
                }
            }
            soundCues += ClassicSoundCue.positionedCues(for: events, lemmings: simulation.lemmings, entrances: simulation.configuration.entrances)
            for event in playbackEvents[simulation.tickCount] ?? [] where event.afterTick == true {
                applyReplayAction(event.action)
            }
        } else {
            let events = history.tick()
            invalidateTerrain(for: events, previousErasureRevision: erasureRevision)
            soundCues += ClassicSoundCue.positionedCues(for: events, lemmings: simulation.lemmings, entrances: simulation.configuration.entrances)
        }
        if !simulation.isNuking { beforeEndRun = nil }
    }

    private func invalidateTerrain(for events: [ClassicDOSEvent], previousErasureRevision: UInt64) {
        let nativeArtErased = nativeScene != nil && simulation.terrain.visualErasureRevision != previousErasureRevision
        if nativeArtErased || events.contains(where: {
            switch $0 {
            case .terrainAdded, .terrainRemoved: return true
            default: return false
            }
        }) { terrainFrame = nil }
    }

    public func targetWallDirection(for target: Int) -> Int? {
        guard let lemming = simulation.lemmings.first(where: { $0.id == target }) else { return nil }
        return LemmingApproachTargeting.wallDirection(x: lemming.foot.x, footY: lemming.foot.y) {
            simulation.terrain.isSolid(x: $0, y: $1)
        }
    }

    public func targetPreference(for control: Int, settings: ClassicSettings) -> MobileTargetPreference {
        guard ClassicSkill.allCases.indices.contains(control) else { return .assignable }
        switch ClassicSkill.allCases[control] {
        case .builder where settings.favorBuilders: return .builder
        case .bomber where settings.favorBombBlockers: return .bombBlocker
        default: return .assignable
        }
    }

    public func targetCandidates(for control: Int) -> [MobileTargetCandidate] {
        guard ClassicSkill.allCases.indices.contains(control) else { return [] }
        let skill = ClassicSkill.allCases[control]
        let results = simulation.assignmentResults(for: skill)
        return simulation.lemmings.enumerated().compactMap { index, lemming in
            guard Self.canHighlight(lemming) else { return nil }
            let result = results[index]
            let state: MobileAssignmentState
            if result == .assigned {
                state = .eligible
            } else if result == .alreadyHasSkill
                || (skill == .climber && lemming.hasClimber)
                || (skill == .floater && lemming.hasFloater)
                || Self.isPerforming(skill, lemming: lemming) {
                state = .alreadyAssigned
            } else {
                state = .unavailable
            }
            return MobileTargetCandidate(
                id: lemming.id,
                point: MobilePoint(x: Double(lemming.foot.x), y: Double(lemming.foot.y - 5)),
                direction: lemming.direction.rawValue,
                assignment: state,
                isBuilding: lemming.action == .building,
                isBuilderContinuation: lemming.action == .building || lemming.action == .shrugging,
                isBlocking: lemming.action == .blocking,
                isPerformingSkill: lemming.hasSkillTargetPriority,
                isBombBlocker: skill == .bomber && lemming.action == .blocking
            )
        }
    }

    public func assignmentRejection(control: Int, to target: Int) -> String? {
        guard ClassicSkill.allCases.indices.contains(control) else { return nil }
        let skill = ClassicSkill.allCases[control]
        let result = simulation.assignmentResult(skill, to: target)
        guard result != .assigned else { return nil }
        let action = simulation.lemmings.first { $0.id == target }?.action.rawValue
        return SkillRejectionFeedback.classic(result, skill: skill.rawValue, action: action)
    }

    @discardableResult
    public func assign(control: Int, to target: Int) -> Bool {
        cachedRender = nil
        guard !isReadOnly, ClassicSkill.allCases.indices.contains(control) else { return false }
        let accepted = history.assign(ClassicSkill.allCases[control], to: target) == .assigned
        if accepted {
            assignmentID = target; assignmentTick = simulation.tickCount
            soundCues += ClassicSoundCue.positionedCues(for: simulation.lastTickEvents,
                lemmings: simulation.lemmings, entrances: simulation.configuration.entrances)
        }
        return accepted
    }

    @discardableResult
    public func adjustReleaseRate(by delta: Int) -> Bool {
        cachedRender = nil
        guard !isReadOnly, delta != 0, !simulation.isComplete else { return false }
        let before = simulation.releaseRate
        history.setReleaseRate(before + delta)
        return simulation.releaseRate != before
    }

    @discardableResult
    public func beginEndRun() -> Bool {
        cachedRender = nil
        guard forum == nil, !isReadOnly, !simulation.isComplete, !simulation.isNuking, beforeEndRun == nil else { return false }
        beforeEndRun = history
        history.beginNuke()
        nukeCount += 1
        return true
    }

    @discardableResult
    public func undoEndRun() -> Bool {
        cachedRender = nil
        guard let beforeEndRun else { return false }
        history = beforeEndRun
        terrainFrame = nil
        if replayInitial.tickCount > 0, history.commands.isEmpty { replayInitial = history.simulation }
        self.beforeEndRun = nil
        usedRewind = true
        undoCount += 1
        return true
    }

    private var ghostReplay: ClassicDOSReplay?
    private var solutionGhost: ClassicSolutionGhost?
    private var ghostFrames: [String: SolutionGhostPixels] = [:]
    private struct SpriteKey: Hashable {
        let pose: ClassicLemmingPose
        let left: Bool
        let phase: Int
        let climber: Bool
        let floater: Bool
    }
    private var spriteFrames: [SpriteKey: MobileSpriteHighlight] = [:]
    private var cachedRender: (selection: MobileTargetSelection?, region: SceneRasterContext.Viewport?, actors: Bool, artworkRevision: String, frame: MobilePixelFrame)?
    public var ghostSolutionEnabled = false { didSet { cachedRender = nil } }
    public var hasGhostSolution: Bool { solutionGhost != nil }
    public var ghostSolutionTick: Int? { solutionGhost?.simulation.tickCount }

    /// Install only after the player has revealed the verified full solution.
    @discardableResult public func installGhostSolution(_ replay: ClassicDOSReplay) -> Bool {
        guard forum == nil, !isReadOnly, let ghost = ClassicSolutionGhost(initial: levelInitial, replay: replay) else { return false }
        solutionGhost = ghost
        ghostReplay = replay
        ghostSolutionEnabled = false
        ghostFrames.removeAll()
        return true
    }

    public func inheritGhostSolution(from previous: ClassicMobileSession) {
        guard let replay = previous.ghostReplay, installGhostSolution(replay) else { return }
        ghostSolutionEnabled = previous.ghostSolutionEnabled
    }

    private var ghostPlayback: HotSeatGhostPlayback?
    public var hotSeatGhosts: HotSeatGhostPlayback? {
        get { ghostPlayback }
        set { ghostPlayback = forum == nil ? newValue : nil; cachedRender = nil }
    }
    public var actionReplayInitial: ActionReplayState? { forum == nil ? .classic(levelInitial) : nil }

    public var lemmingInspection: LemmingInspection? {
        guard !isReadOnly else { return nil }
        let commands = history.appliedCommands.compactMap {
            try? LeaderboardActionReplay.Command.classic(.init(tick: $0.tick, action: $0.action, afterTick: true))
        }
        return try? LemmingInspection(initial: .classic(levelInitial), current: .classic(simulation), commands: commands, familiarNames: familiarNamesStore)
    }

    public func actionCapture() throws -> MobileActionCapture? {
        // Older checkpoints without history start part-way through. Their commands cannot replay from tick 0.
        guard !isReadOnly, replayInitial.tickCount == 0 else { return nil }
        let commands = try history.appliedCommands.map {
            try LeaderboardActionReplay.Command.classic(.init(tick: $0.tick, action: $0.action, afterTick: true))
        }
        return .init(initial: .classic(levelInitial), final: .classic(simulation), commands: commands)
    }

    private func drawHotSeatGhosts(into pixels: inout Data, width: Int, height: Int, scale: Int) {
        guard ghostPlayback != nil else { return }
        let ghosts = ghostPlayback!.states(at: simulation.tickCount) { state -> ClassicDOSSimulation? in
            if case let .classic(ghost) = state { return ghost }
            return nil
        }
        for ghost in ghosts {
            for lemming in ghost.state.lemmings where lemming.isActive {
                guard let sprite = spriteHighlight(lemming) else { continue }
                let key = "\(sprite.cacheKey)|\(ghost.colour.rawValue)"
                let frame = ghostFrames[key] ?? SolutionGhostPixels(rgba: sprite.frame.rgba,
                    width: sprite.frame.width, height: sprite.frame.height, pixelScale: scale, colour: ghost.colour)
                if ghostFrames.count >= 512 { ghostFrames.removeAll(keepingCapacity: true) }
                ghostFrames[key] = frame
                Self.composite(frame.rgba, sourceWidth: frame.width, sourceHeight: frame.height,
                    atX: Int(sprite.rect.x * Double(scale)) - frame.padding,
                    y: Int(sprite.rect.y * Double(scale)) - frame.padding,
                    into: &pixels, width: width, height: height)
            }
        }
    }

    private func drawSolutionGhost(into pixels: inout Data, width: Int, height: Int, scale: Int) {
        guard ghostSolutionEnabled, solutionGhost != nil else { return }
        solutionGhost?.synchronise(to: simulation.tickCount)
        guard let ghost = solutionGhost else { return }
        for lemming in ghost.simulation.lemmings where lemming.isActive {
            guard let sprite = spriteHighlight(lemming) else { continue }
            let frame = ghostFrames[sprite.cacheKey] ?? SolutionGhostPixels(rgba: sprite.frame.rgba,
                width: sprite.frame.width, height: sprite.frame.height, pixelScale: scale)
            if ghostFrames.count >= 512 { ghostFrames.removeAll(keepingCapacity: true) }
            ghostFrames[sprite.cacheKey] = frame
            Self.composite(frame.rgba, sourceWidth: frame.width, sourceHeight: frame.height,
                atX: Int(sprite.rect.x * Double(scale)) - frame.padding,
                y: Int(sprite.rect.y * Double(scale)) - frame.padding,
                into: &pixels, width: width, height: height)
        }
    }

    public func hintMapFrame() -> MobilePixelFrame? {
        guard let renderedLevel else { return nil }
        if let artworkProvider, artworkProvider.isEnabled, let frame = artworkProvider.scene(renderedLevel, simulation: levelInitial) {
            return frame
        }
        if let nativeScene {
            return try? .init(width: renderedLevel.width * 2, height: renderedLevel.height * 2, rgba: nativeScene.rgba(simulation: levelInitial))
        }
        let pixels = ClassicSceneFrame.rgba(renderedLevel, simulation: levelInitial, terrain: renderedLevel.rgba)
        return try? .init(width: renderedLevel.width, height: renderedLevel.height, rgba: pixels)
    }

    public func render(highlight: MobileTargetSelection?) throws -> MobilePixelFrame {
        let artworkRevision = artworkProvider?.revision ?? "native"
        if let cachedRender, cachedRender.selection == highlight, cachedRender.region == SceneRasterContext.viewport,
           cachedRender.actors == SceneRasterContext.drawActors.wrappedValue, cachedRender.artworkRevision == artworkRevision { return cachedRender.frame }
        guard let renderedLevel else { throw MobileSessionError.frameUnavailable }
        let activeArtwork = artworkProvider.flatMap { $0.isEnabled ? $0 : nil }
        let scale = activeArtwork?.renderScale ?? (nativeScene == nil ? 1 : 2)
        let width = renderedLevel.width * scale, height = renderedLevel.height * scale
        if !terrainLease.reserve(bytes: width * height * 4) { terrainFrame = nil }
        if activeArtwork == nil, terrainFrame == nil {
            terrainFrame = nativeScene?.terrainFrame(terrain: simulation.terrain)
                ?? ClassicSceneFrame.terrainRGBA(renderedLevel, terrain: simulation.terrain)
        }
        // The frame stays in one buffer from composition to presentation.
        // Apple TV has no app EDR. Reduced colour depth keeps the period look.
        #if os(tvOS)
        let wantsGlints = false
        #else
        let wantsGlints = settings?.hdEffectsEnabled != false && settings?.colorDepth != .amigaOCS
        #endif
        let native = (activeArtwork == nil ? nativeScene : nil).map { scene in
            wantsGlints ? scene.rgbaWithArrowGlints(simulation: simulation, terrain: terrainFrame)
                : (rgba: scene.rgba(simulation: simulation, terrain: terrainFrame), glints: nil)
        }
        var pixels: Data
        if let activeArtwork {
            guard let frame = activeArtwork.scene(renderedLevel, simulation: simulation) else { throw MobileSessionError.frameUnavailable }
            pixels = frame.rgba
        } else {
            pixels = native?.rgba ?? ClassicSceneFrame.rgba(renderedLevel, simulation: simulation, terrain: terrainFrame)
        }
        if SceneRasterContext.drawActors.wrappedValue {
            drawSolutionGhost(into: &pixels, width: width, height: height, scale: scale)
            drawHotSeatGhosts(into: &pixels, width: width, height: height, scale: scale)
            if activeArtwork != nil || (assets != nil && palette.count >= 8) {
                var crowdShadow = MobileCrowdShadow()
                for lemming in simulation.lemmings where lemming.isActive {
                    if lemming.action == .exploding,
                       !ExplosionPixelSpray.popIsVisible(age: lemming.animationFrame,
                           enhanced: settings?.hdEffectsEnabled != false, singleFrameArtwork: activeArtwork == nil) { continue }
                    if let sprite = spriteHighlight(lemming) {
                        if lemming.action != .exploding {
                            pixels.withUnsafeMutableBytes { destination in
                                sprite.frame.rgba.withUnsafeBytes { (source: UnsafeRawBufferPointer) in
                                    crowdShadow.cast(spriteWidth: sprite.frame.width, spriteHeight: sprite.frame.height,
                                        x: Int(sprite.rect.x * Double(scale)), y: Int(sprite.rect.y * Double(scale)),
                                        width: width, height: height, pixels: destination,
                                        opaque: { sx, sy in source[(sy * sprite.frame.width + sx) * 4 + 3] >= 128 })
                                }
                            }
                        }
                        Self.composite(sprite.frame.rgba, sourceWidth: sprite.frame.width, sourceHeight: sprite.frame.height,
                            atX: Int(sprite.rect.x * Double(scale)), y: Int(sprite.rect.y * Double(scale)), into: &pixels, width: width, height: height)
                    }
                }
            }
            }
        selectionSprite = nil
        if let highlight, settings?.lemmingSelectionStyle == .modern,
           let lemming = simulation.lemmings.first(where: { $0.id == highlight.id && Self.canHighlight($0) }) {
            selectionSprite = spriteHighlight(lemming)
        }
        assignmentSprite = assignmentProgress == nil ? nil : assignmentID.flatMap { id in
            simulation.lemmings.first(where: { $0.id == id && Self.canHighlight($0) }).flatMap(spriteHighlight)
        }
        if let highlight, simulation.lemmings.contains(where: { $0.id == highlight.id && Self.canHighlight($0) }) {
            Self.drawReticle(highlight, into: &pixels, width: width, height: height, scale: scale)
        }
        if settings?.colorDepth == .amigaOCS {
            pixels.withUnsafeMutableBytes { (pixels: UnsafeMutableRawBufferPointer) in
                for offset in stride(from: 0, to: pixels.count, by: 4) {
                    for channel in 0..<3 { pixels[offset + channel] = MobileColourDepth.ocs[Int(pixels[offset + channel])] }
                }
            }
        }
        let frame = try MobilePixelFrame(width: width, height: height, rgba: pixels, arrowGlints: native?.glints)
        cachedRender = (highlight, SceneRasterContext.viewport, SceneRasterContext.drawActors.wrappedValue, artworkRevision, frame)
        if !terrainLease.reserve(bytes: width * height * 4) { terrainFrame = nil }
        return frame
    }

    public func checkpointPayload() throws -> Data {
        try prepareCheckpointPayload().encode()
    }

    private var forumCheckpoint: ClassicForumChallengeCheckpoint? {
        guard let context = forum, let event = forumEvent else { return nil }
        return .init(leaderboardID: event.leaderboardID, utcDay: context.day, attemptID: context.attemptID,
            mode: .replayVerified, tick: simulation.tickCount,
            events: history.appliedCommands.map { .init(tick: $0.tick, action: $0.action, afterTick: true) })
    }

    fileprivate func forumAttempt(calendar: ClassicForumChallengeCalendar, day: Int) throws -> ClassicMobileSession {
        let run = try ClassicForumChallengeSession(calendar: calendar, onUTC: day, base: levelInitial)
        let result = ClassicMobileSession(simulation: run.simulation, renderedLevel: renderedLevel, assets: assets,
            palette: palette, levelIdentifier: "forum-daily/" + run.event.leaderboardID,
            levelIndex: levelIndex, startX: Int(initialCameraOrigin.x), authoredLevel: authoredLevel, ground: ground,
            artworkFamily: artworkFamily, artworkMatch: artworkMatch, artworkRoot: artworkRoot)
        result.history = run.history
        result.forum = .init(calendar: calendar, pristine: levelInitial, day: day, attemptID: run.attemptID)
        result.artworkProvider = artworkProvider
        result.familiarNamesStore = nil
        return result
    }

    public func recordForumFinish(ledger: inout ClassicForumChallengeLedger) throws -> ClassicForumChallengeRecordedAttempt {
        guard let context = forum, let saved = forumCheckpoint else { throw MobileSessionError.invalidCheckpoint }
        let restored = try ClassicForumChallengeSession.restoring(saved, calendar: context.calendar, base: context.pristine)
        guard ClassicDOSReplayRecorder.stateHash(of: restored.simulation) == ClassicDOSReplayRecorder.stateHash(of: simulation)
        else { throw ClassicForumChallengeSessionError.resultMismatch }
        return try restored.finish(calendar: context.calendar, ledger: &ledger)
    }

    public func prepareCheckpointPayload() -> MobileCheckpointPayload {
        if let checkpoint = forumCheckpoint { return MobileCheckpointPayload(checkpoint) }
        return MobileCheckpointPayload(Checkpoint(
            initialStateHash: initialStateHash,
            simulation: simulation,
            beforeEndRun: beforeEndRun?.simulation,
            nukeCount: nukeCount,
            rewindCount: rewindCount,
            undoCount: undoCount,
            usedRewind: usedRewind,
            history: history,
            beforeEndRunHistory: beforeEndRun,
            replayInitial: replayInitial,
            bonusSkillID: bonusSkillID
        ))
    }

    public func restoreCheckpointPayload(_ data: Data) throws {
        cachedRender = nil
        terrainFrame = nil
        if var context = forum {
            let saved = try JSONDecoder().decode(ClassicForumChallengeCheckpoint.self, from: data)
            guard saved.utcDay == context.day, saved.mode == .replayVerified else { throw MobileSessionError.invalidCheckpoint }
            let restored = try ClassicForumChallengeSession.restoring(saved, calendar: context.calendar, base: context.pristine)
            guard !restored.simulation.isComplete else { throw MobileSessionError.invalidCheckpoint }
            context.attemptID = restored.attemptID
            forum = context
            history = restored.history
            return
        }
        let checkpoint = try JSONDecoder().decode(Checkpoint.self, from: data)
        guard [1, 2].contains(checkpoint.version) else { throw MobileCheckpointError.version }
        guard checkpoint.initialStateHash == initialStateHash else { throw MobileSessionError.changedLevel }
        let restored = checkpoint.simulation
        guard restored.terrain.width == simulation.terrain.width,
              restored.terrain.height == simulation.terrain.height,
              !restored.isComplete else {
            throw MobileSessionError.invalidCheckpoint
        }
        if let restoredHistory = checkpoint.history {
            guard ClassicDOSReplayRecorder.stateHash(of: restoredHistory.simulation)
                == ClassicDOSReplayRecorder.stateHash(of: restored),
                restoredHistory.appliedCommands.allSatisfy({ $0.tick <= restored.tickCount }) else {
                throw MobileSessionError.invalidCheckpoint
            }
            history = restoredHistory
        } else { history = ClassicDOSRewind(simulation: restored) }
        history.recoverAttemptScoring()
        history.recoverVisualErasures()
        beforeEndRun = checkpoint.beforeEndRunHistory
            ?? checkpoint.beforeEndRun.map { ClassicDOSRewind(simulation: $0) }
        beforeEndRun?.recoverAttemptScoring()
        beforeEndRun?.recoverVisualErasures()
        replayInitial = checkpoint.replayInitial ?? restored
        usedRewind = checkpoint.usedRewind ?? false
        nukeCount = checkpoint.nukeCount ?? (restored.isNuking ? 1 : 0)
        rewindCount = checkpoint.rewindCount ?? 0
        undoCount = checkpoint.undoCount ?? 0
        bonusSkillID = checkpoint.bonusSkillID
    }

    public var earliestRewindTick: Int { isReadOnly ? replayInitial.tickCount : history.earliestTick }

    public func prepareSeek(to tick: Int, backwardSteps: Int) -> MobileSeekOperation? {
        if isReadOnly {
            guard tick >= replayInitial.tickCount, tick <= (playbackEndTick ?? Int.max) else { return nil }
            let copy = ClassicMobileSession(simulation: replayInitial, renderedLevel: renderedLevel,
                assets: assets, palette: palette, levelIdentifier: levelIdentifier, levelIndex: levelIndex,
                startX: Int(initialCameraOrigin.x), authoredLevel: authoredLevel, ground: ground,
                artworkFamily: artworkFamily, artworkMatch: artworkMatch, artworkRoot: artworkRoot)
            copy.artworkProvider = artworkProvider
            copy.playbackReplay = playbackReplay; copy.playbackEvents = playbackEvents
            copy.playbackEndTick = playbackEndTick
            copy.resetReplay()
            let originalTick = simulation.tickCount
            return MobileSeekOperation { [weak self] deadline in
                while copy.simulation.tickCount < tick, !copy.simulation.isComplete {
                    copy.tick()
                    if ProcessInfo.processInfo.systemUptime >= deadline { return false }
                }
                guard let self, self.simulation.tickCount == originalTick, copy.simulation.tickCount == tick else {
                    throw MobileSessionError.invalidCheckpoint
                }
                self.history = copy.history
                self.playbackSkillHistory = copy.playbackSkillHistory
                self.playbackAssignedSkills = copy.playbackAssignedSkills
                self.cachedRender = nil; self.terrainFrame = nil; self.beforeEndRun = nil
                self.soundCues.removeAll(keepingCapacity: true)
                return true
            }
        }
        guard tick < simulation.tickCount, tick >= history.earliestTick,
              var cursor = history.preparedSeek(toTick: tick) else { return nil }
        let originalTick = simulation.tickCount
        return MobileSeekOperation { [weak self] deadline in
            while cursor.currentTick < tick {
                guard cursor.seek(toTick: cursor.currentTick + 1) else { throw MobileSessionError.invalidCheckpoint }
                if ProcessInfo.processInfo.systemUptime >= deadline { return false }
            }
            guard let self, self.simulation.tickCount == originalTick else { throw CancellationError() }
            self.history = cursor
            self.cachedRender = nil
            self.terrainFrame = nil
            self.beforeEndRun = nil
            self.soundCues.removeAll(keepingCapacity: true)
            if !self.isReadOnly { self.usedRewind = true; self.rewindCount += max(1, backwardSteps) }
            return true
        }
    }

    @discardableResult public func rewind(seconds: Double) -> Bool {
        cachedRender = nil
        terrainFrame = nil
        beforeEndRun = nil
        soundCues.removeAll(keepingCapacity: true)
        if isReadOnly {
            guard seconds.isFinite, seconds >= 0 else { return false }
            let available = max(0, simulation.tickCount - replayInitial.tickCount)
            let ticks = Int(min(Double(available), (seconds * ticksPerSecond).rounded()))
            return seekReplay(to: simulation.tickCount - ticks)
        }
        let previous = simulation.tickCount
        let result = history.rewind(seconds: seconds)
        if result, simulation.tickCount < previous { usedRewind = true; rewindCount += 1 }
        return result
    }

    @discardableResult public func stepBackward() -> Bool {
        cachedRender = nil
        terrainFrame = nil
        beforeEndRun = nil
        soundCues.removeAll(keepingCapacity: true)
        if isReadOnly { return seekReplay(to: simulation.tickCount - 1) }
        let result = history.stepBackward()
        if result { usedRewind = true; rewindCount += 1 }
        return result
    }

    @discardableResult public func stepForward() -> Bool {
        guard !simulation.isComplete, playbackEndTick.map({ simulation.tickCount < $0 }) ?? true else { return false }
        tick()
        return true
    }

    public func resumeFromCurrentTick() {
        if !isReadOnly { history.resumeFromCurrentTick() }
    }

    public func replayDocument() throws -> Data? {
        guard forum == nil else { return nil }
        let hash = ClassicDOSReplayRecorder.stateHash(of: replayInitial)
        let outcome = ClassicDOSReplayOutcome(ticks: simulation.tickCount,
            released: simulation.releasedCount, saved: simulation.savedCount,
            required: simulation.effectiveRequiredToSave, didWin: simulation.didWin,
            stateHash: ClassicDOSReplayRecorder.stateHash(of: simulation))
        return try JSONEncoder().encode(ClassicDOSReplay(rank: "", number: levelIndex + 1,
            title: levelIdentifier, initialStateHash: hash,
            initialLevelFingerprint: replayInitial.levelSourceFingerprint,
            events: history.appliedCommands.map { .init(tick: $0.tick, action: $0.action, afterTick: true) },
            expected: outcome))
    }

    public func makeReplaySession(document: Data) throws -> (any MobileGameSession)? {
        guard forum == nil else { return nil }
        let replay = try JSONDecoder().decode(ClassicDOSReplay.self, from: document)
        if let expectedFingerprint = replay.initialLevelFingerprint,
           expectedFingerprint != levelInitial.levelSourceFingerprint {
            throw MobileSessionError.changedLevel
        }
        let start: ClassicDOSSimulation
        if replay.initialStateHash == ClassicDOSReplayRecorder.stateHash(of: levelInitial) { start = levelInitial }
        else if replay.initialStateHash == ClassicDOSReplayRecorder.stateHash(of: replayInitial) { start = replayInitial }
        else { throw MobileSessionError.changedLevel }
        guard replay.events.allSatisfy({ $0.tick >= start.tickCount && $0.tick <= (replay.expected?.ticks ?? Int.max) }) else {
            throw MobileSessionError.invalidCheckpoint
        }
        let result = ClassicMobileSession(simulation: start, renderedLevel: renderedLevel,
            assets: assets, palette: palette, levelIdentifier: levelIdentifier, levelIndex: levelIndex,
            startX: Int(initialCameraOrigin.x), authoredLevel: authoredLevel, ground: ground, artworkFamily: artworkFamily, artworkMatch: artworkMatch, artworkRoot: artworkRoot)
        result.artworkProvider = artworkProvider
        if let settings { result.applySettings(settings) }
        result.playbackReplay = replay
        result.playbackEvents = Dictionary(grouping: replay.events, by: \.tick)
        result.playbackEndTick = replay.expected?.ticks
        result.replayMoveNavigation = .classic(initial: start, replay: replay)
        result.resetReplay()
        return result
    }

    private func resetReplay() {
        terrainFrame = nil
        playbackSkillHistory.removeAll(keepingCapacity: true)
        playbackAssignedSkills.removeAll(keepingCapacity: true)
        var initial = replayInitial
        for event in playbackReplay?.events ?? [] where event.afterTick != true {
            if case let .assign(id, skill) = event.action {
                _ = initial.schedule(.init(tick: event.tick, lemmingID: id, skill: skill))
            }
        }
        history = ClassicDOSRewind(simulation: initial)
        for event in playbackEvents[initial.tickCount] ?? [] { applyReplayAction(event.action) }
    }

    public func seekReplay(to target: Int) -> Bool {
        cachedRender = nil
        guard isReadOnly, target >= replayInitial.tickCount, target <= (playbackEndTick ?? Int.max) else { return false }
        if target < simulation.tickCount { resetReplay() }
        while simulation.tickCount < target, !simulation.isComplete { tick() }
        soundCues.removeAll(keepingCapacity: true)
        return simulation.tickCount == target
    }

    private func recordReplaySkill(_ skill: ClassicSkill) {
        playbackAssignedSkills[skill.rawValue, default: 0] += 1
        playbackSkillHistory.append(.init(tick: simulation.tickCount, name: skill.rawValue.capitalized))
        if playbackSkillHistory.count > 3 { playbackSkillHistory.removeFirst() }
    }

    private func applyReplayAction(_ action: ClassicDOSReplayAction) {
        switch action {
        case let .assign(id, skill):
            if history.assign(skill, to: id) == .assigned {
                recordReplaySkill(skill)
                soundCues += ClassicSoundCue.positionedCues(for: simulation.lastTickEvents,
                    lemmings: simulation.lemmings, entrances: simulation.configuration.entrances)
            }
        case let .releaseRate(value): history.setReleaseRate(value)
        case let .bonusSkill(skill): _ = history.grantBonusSkill(skill)
        case .nuke: history.beginNuke()
        }
    }

    public var usesMonochromeHUDArtwork: Bool {
        nativeArtwork?.monochrome == true && artworkProvider?.isEnabled != true
    }

    public var authoredSkillIcons: [MobilePixelFrame]? {
        guard settings?.graphics == .macintosh, let nativeArtwork, artworkProvider?.isEnabled != true else { return nil }
        let controls = ClassicSkill.allCases.indices
        let icons = controls.compactMap { control -> MobilePixelFrame? in
            guard let frame = nativeArtwork.skillPanelIcon(control) else { return nil }
            return try? MobilePixelFrame(width: frame.width, height: frame.height, rgba: frame.rgba)
        }
        return icons.count == controls.count ? icons : nil
    }

    public func skillCursorFrame(control: Int) -> MobilePixelFrame? {
        if let artworkProvider, artworkProvider.isEnabled { return artworkProvider.skill(control: control) }
        let poses: [ClassicLemmingPose] = [.climbing, .floating, .ohNo, .blocking, .building, .bashing, .mining, .digging]
        guard poses.indices.contains(control), let assets, palette.count >= 8 else { return nil }
        let pose = poses[control]
        if let frame = nativeArtwork?.lemming(pose: pose, left: false, tick: 0) {
            return try? MobilePixelFrame(width: frame.width, height: frame.height, rgba: frame.rgba)
        }
        guard let animation = assets.animation(for: pose, direction: .right) ?? assets.animation(for: pose, direction: .none),
            let frame = animation.frames.first, let rgba = try? frame.rgba(using: palette) else { return nil }
        return try? MobilePixelFrame(width: frame.width, height: frame.height, rgba: rgba)
    }

    public var availableGraphics: [ClassicGraphicsSource] {
        guard authoredLevel != nil, renderedLevel != nil, let artworkFamily, let artworkRoot else { return [.dosVGA] }
        let optionalSources: [ClassicGraphicsSource] = [.amiga, .macintosh, .macintoshMonochrome]
        let installed = optionalSources.filter { source in
            if source == .amiga, let artworkMatch, let authoredLevel {
                guard (artworkMatch.share(of: authoredLevel) ?? 1) >= 0.5,
                      authoredLevel.specialStyle == 0 || artworkMatch.special else { return false }
            }
            let folder = source == .amiga ? "AmigaArtwork"
                : source == .macintoshMonochrome ? "MacArtwork/monochrome" : "MacArtwork"
            let directory = artworkRoot.appendingPathComponent(folder).appendingPathComponent(artworkFamily)
            return (try? ClassicMobileArtworkCache.shared.load(directory)) != nil
        }
        return [.dosVGA] + installed
    }

    public func applySettings(_ settings: ClassicSettings) {
        cachedRender = nil
        let changed = self.settings?.graphics != settings.graphics
        if changed || self.settings?.showClassicSkillBackpacks != settings.showClassicSkillBackpacks {
            spriteFrames.removeAll(keepingCapacity: true)
        }
        self.settings = settings
        ghostFrames.removeAll(keepingCapacity: true)
        guard changed else { return }
        terrainFrame = nil
        nativeScene = nil; nativeArtwork = nil
        guard [.macintosh, .macintoshMonochrome, .amiga].contains(settings.graphics), let authoredLevel, let renderedLevel,
              let artworkFamily, let artworkRoot else { return }
        if settings.graphics == .amiga, let artworkMatch {
            guard (artworkMatch.share(of: authoredLevel) ?? 1) >= 0.5,
                authoredLevel.specialStyle == 0 || artworkMatch.special else { return }
        }
        let source = settings.graphics == .amiga ? "AmigaArtwork"
            : settings.graphics == .macintoshMonochrome ? "MacArtwork/monochrome" : "MacArtwork"
        let directory = artworkRoot.appendingPathComponent(source).appendingPathComponent(artworkFamily)
        let art = try? (artworkRoot == Bundle.main.resourceURL
            ? ClassicMobileArtworkCache.shared.load(directory) : ClassicMacArtwork(directory: directory))
        guard let art,
              let scene = try? ClassicMacScene(level: authoredLevel, rendered: renderedLevel, artwork: art,
                  groundSet: ground, match: artworkMatch, reconstructUnmatched: settings.graphics != .amiga) else { return }
        nativeArtwork = art; nativeScene = scene
    }

    static func family(for title: ClassicTitle?) -> String? {
        switch title {
        case .lemmings: return "lemmings"
        case .ohNoMoreLemmings: return "ohno"
        case .xmasLemmings1991, .xmasLemmings1992: return "xmas"
        case .holidayLemmings1993, .holidayLemmings1994: return "holiday"
        default: return nil
        }
    }

    public func drainSoundCues() -> [PositionedSoundCue] {
        defer { soundCues.removeAll(keepingCapacity: true) }
        return soundCues
    }

    public func releaseTransientResources() { terrainLease.release(); terrainFrame = nil; cachedPanelFrame = nil; ghostFrames.removeAll(); spriteFrames.removeAll(); cachedRender = nil }

    private func spriteHighlight(_ lemming: ClassicDOSLemming) -> MobileSpriteHighlight? {
        if let artworkProvider, artworkProvider.isEnabled,
           let source = artworkProvider.sprite(lemming, simulation: simulation) {
            let scale = artworkProvider.renderScale
            let pack = settings?.showClassicSkillBackpacks == true
                ? Self.backpackPixels(source.frame.rgba, width: source.frame.width, height: source.frame.height,
                    lemming: lemming, pose: Self.pose(for: lemming.action), scale: scale)
                : (pixels: [UInt8](source.frame.rgba), width: source.frame.width, padding: 0)
            guard let frame = try? MobilePixelFrame(width: pack.width, height: source.frame.height, rgba: Data(pack.pixels)) else { return nil }
            return .init(frame: frame,
                rect: .init(x: source.rect.x - Double(pack.padding) / Double(scale), y: source.rect.y,
                    width: Double(pack.width) / Double(scale), height: source.rect.height),
                cacheKey: source.cacheKey + "/\(settings?.showClassicSkillBackpacks == true)/\(lemming.hasClimber)/\(lemming.hasFloater)",
                time: settings?.reduceMotion == true || settings?.reduceFlashes == true ? nil : source.time,
                direction: source.direction)
        }
        guard let assets else { return nil }
        let pose = Self.pose(for: lemming.action)
        let left = lemming.direction == .left
        let direction: ClassicSpriteDirection = left ? .left : .right
        guard let animation = assets.animation(for: pose, direction: direction)
            ?? assets.animation(for: pose, direction: .none), !animation.frames.isEmpty else { return nil }
        let phase = nativeScene != nil && nativeArtwork?.lemming(pose: pose, left: left, tick: lemming.animationFrame) != nil
            ? ClassicMacArtwork.lemmingFrameIndex(pose: pose, left: left, tick: lemming.animationFrame)
            : abs(lemming.animationFrame) % animation.frames.count
        let key = SpriteKey(pose: pose, left: left, phase: phase,
            climber: lemming.hasClimber, floater: lemming.hasFloater)
        let sprite: MobileSpriteHighlight
        if let cached = spriteFrames[key] { sprite = cached }
        else {
            guard let generated = makeSpriteHighlight(lemming) else { return nil }
            sprite = .init(frame: generated.frame,
                rect: .init(x: generated.rect.x - Double(lemming.foot.x), y: generated.rect.y - Double(lemming.foot.y),
                    width: generated.rect.width, height: generated.rect.height),
                cacheKey: generated.cacheKey, time: nil)
            if spriteFrames.count >= 512 { spriteFrames.removeAll(keepingCapacity: true) }
            spriteFrames[key] = sprite
        }
        let reduced = settings?.reduceMotion == true || settings?.reduceFlashes == true
        // The cached rect follows the foot; the Mac door offset depends on the exit.
        let doorShift = pose == .exiting && nativeArtwork?.lemming(pose: pose, left: left, tick: lemming.animationFrame) != nil
            ? Double(nativeScene?.exitingShift(footX: lemming.foot.x, footY: lemming.foot.y,
                spriteOffsetX: animation.offsetX) ?? 0) / 2 : 0
        return .init(frame: sprite.frame,
            rect: .init(x: sprite.rect.x + Double(lemming.foot.x) + doorShift, y: sprite.rect.y + Double(lemming.foot.y),
                width: sprite.rect.width, height: sprite.rect.height),
            cacheKey: sprite.cacheKey, time: reduced ? nil : Double(simulation.tickCount) / ticksPerSecond,
            direction: left ? -1 : 1)
    }

    private func makeSpriteHighlight(_ lemming: ClassicDOSLemming) -> MobileSpriteHighlight? {
        guard let assets, palette.count >= 8 else { return nil }
        let pose = Self.pose(for: lemming.action)
        let direction: ClassicSpriteDirection = lemming.direction == .left ? .left : .right
        guard let animation = assets.animation(for: pose, direction: direction)
            ?? assets.animation(for: pose, direction: .none), !animation.frames.isEmpty else { return nil }
        let index = abs(lemming.animationFrame) % animation.frames.count
        let frame = animation.frames[index]
        if nativeScene != nil, var native = nativeArtwork?.lemming(pose: pose, left: lemming.direction == .left, tick: lemming.animationFrame) {
            if nativeArtwork?.monochrome == true, settings?.showClassicSkillBackpacks == true {
                native = ClassicMonochromeBackpack.render(native,
                    kind: .assigned(climber: lemming.hasClimber, floater: lemming.hasFloater),
                    pose: pose, left: lemming.direction == .left)
            }
            let pack = settings?.showClassicSkillBackpacks == true && nativeArtwork?.monochrome != true
                ? Self.backpackPixels(native.rgba, width: native.width, height: native.height, lemming: lemming, pose: pose, scale: 2)
                : (pixels: [UInt8](native.rgba), width: native.width, padding: 0)
            guard let bitmap = try? MobilePixelFrame(width: pack.width, height: native.height, rgba: Data(pack.pixels)) else { return nil }
            let key = "native/\(levelFingerprint)/\(String(describing: settings?.graphics))/\(pose)/\(direction)/\(lemming.animationFrame)/\(lemming.hasClimber)/\(lemming.hasFloater)/\(settings?.showClassicSkillBackpacks == true)"
            let reduced = settings?.reduceMotion == true || settings?.reduceFlashes == true
            return .init(frame: bitmap,
                rect: .init(x: Double(lemming.foot.x + animation.offsetX) + Double(native.x - pack.padding) / 2,
                    y: Double(lemming.foot.y + animation.offsetY) + Double(native.y) / 2,
                    width: Double(pack.width) / 2, height: Double(native.height) / 2),
                cacheKey: key, time: reduced ? nil : Double(simulation.tickCount) / ticksPerSecond)
        }
        guard let rgba = try? frame.rgba(using: palette) else { return nil }
        let pack = settings?.showClassicSkillBackpacks == true
            ? Self.backpackPixels(rgba, width: frame.width, height: frame.height, lemming: lemming, pose: pose)
            : (pixels: [UInt8](rgba), width: frame.width, padding: 0)
        guard let bitmap = try? MobilePixelFrame(width: pack.width, height: frame.height, rgba: Data(pack.pixels)) else { return nil }
        let reduced = settings?.reduceMotion == true || settings?.reduceFlashes == true
        return .init(frame: bitmap,
            rect: .init(x: Double(lemming.foot.x + animation.offsetX - pack.padding), y: Double(lemming.foot.y + animation.offsetY),
                        width: Double(pack.width), height: Double(frame.height)),
            cacheKey: "\(levelFingerprint)/\(pose)/\(direction)/\(index)/\(lemming.hasClimber)/\(lemming.hasFloater)/\(settings?.showClassicSkillBackpacks == true)",
            time: reduced ? nil : Double(simulation.tickCount) / ticksPerSecond)
    }

    private static func canHighlight(_ lemming: ClassicDOSLemming) -> Bool {
        guard lemming.isActive else { return false }
        switch lemming.action {
        case .exploding, .splatting, .drowning, .vaporizing, .exiting: return false
        default: return true
        }
    }

    private static func isPerforming(_ skill: ClassicSkill, lemming: ClassicDOSLemming) -> Bool {
        switch skill {
        case .bomber: return lemming.bomberCountdown != nil
        case .blocker: return lemming.action == .blocking
        case .builder: return lemming.action == .building
        case .basher: return lemming.action == .bashing
        case .miner: return lemming.action == .mining
        case .digger: return lemming.action == .digging
        case .climber, .floater: return false
        }
    }

    private static func pose(for action: ClassicDOSAction) -> ClassicLemmingPose {
        switch action {
        case .walking: return .walking
        case .falling: return .falling
        case .jumping: return .jumping
        case .climbing: return .climbing
        case .hoisting: return .postClimb
        case .floating: return .floating
        case .splatting: return .splatting
        case .exiting: return .exiting
        case .drowning: return .drowning
        case .vaporizing: return .frying
        case .blocking: return .blocking
        case .building: return .building
        case .shrugging: return .shrugging
        case .bashing: return .bashing
        case .mining: return .mining
        case .digging: return .digging
        case .ohNo: return .ohNo
        case .exploding: return .explosion
        }
    }

    private static func backpackPalette(for lemming: ClassicDOSLemming, pose: ClassicLemmingPose)
        -> (light: UInt32, base: UInt32, shade: UInt32)? {
        guard lemming.hasClimber || lemming.hasFloater else { return nil }
        switch pose {
        case .drowning, .splatting, .frying, .explosion, .exiting: return nil
        default: break
        }
        if lemming.hasClimber && lemming.hasFloater { return (0xCE8AF0, 0x9B4EC6, 0x602A87) }
        if lemming.hasFloater { return (0xFFC04B, 0xF08524, 0xB24814) }
        return (0xCD9553, 0x975C2F, 0x643A20)
    }

    private static func backpackPixels(_ source: Data, width: Int, height: Int,
        lemming: ClassicDOSLemming, pose: ClassicLemmingPose, scale: Int = 1) -> (pixels: [UInt8], width: Int, padding: Int) {
        guard let palette = backpackPalette(for: lemming, pose: pose) else { return ([UInt8](source), width, 0) }
        let padding = 2 * scale, outputWidth = width + 4 * scale
        var pixels = [UInt8](repeating: 0, count: outputWidth * height * 4)
        var hairTop = height
        var body: [(x: Int, y: Int)] = []
        for y in 0..<height { for x in 0..<width {
            let from = (y * width + x) * 4, to = (y * outputWidth + x + padding) * 4
            for channel in 0..<4 { pixels[to + channel] = source[from + channel] }
            guard source[from + 3] > 0 else { continue }
            let r = Int(source[from]), g = Int(source[from + 1]), b = Int(source[from + 2])
            if g > 100 && g > r * 2 && g > b * 2 { hairTop = min(hairTop, y) }
            if (b > 128 && b > r * 2 && b > g * 2) || (r > 128 && r > g * 2 && r > b * 2) { body.append((x, y)) }
        } }
        let upright = body.filter { $0.y >= hairTop + 3 * scale }
        let torso = upright.isEmpty ? body : upright
        guard let top = torso.map(\.y).min() else { return (pixels, outputWidth, padding) }
        let shoulders = torso.filter { $0.y < top + 2 * scale }
        var left = lemming.direction == .left
        if pose == .floating || pose == .umbrellaOpening { left.toggle() }
        guard let back = left ? shoulders.map(\.x).max() : shoulders.map(\.x).min() else { return (pixels, outputWidth, padding) }
        let origin = padding + (left ? back + scale : back - 2 * scale)
        let colours = [palette.light, palette.base, palette.shade].map {
            [UInt8(truncatingIfNeeded: $0 >> 16), UInt8(truncatingIfNeeded: $0 >> 8), UInt8(truncatingIfNeeded: $0)]
        }
        for y in 0..<(3 * scale) where top + y < height { for x in 0..<(2 * scale) {
            let px = origin + x
            guard (0..<outputWidth).contains(px) else { continue }
            let index = ((top + y) * outputWidth + px) * 4
            let r = Int(pixels[index]), g = Int(pixels[index + 1]), b = Int(pixels[index + 2])
            if pixels[index + 3] > 0 && ((g > 100 && g > r * 2 && g > b * 2)
                || (r > 180 && g > 150 && b > 130) || (r > 220 && g > 120 && b < 70)) { continue }
            let colour = colours[y / scale == 0 ? 0 : ((left ? x / scale == 1 : x / scale == 0) ? 2 : 1)]
            for channel in 0..<3 { pixels[index + channel] = colour[channel] }
            pixels[index + 3] = 255
        } }
        return (pixels, outputWidth, padding)
    }

    /// Reads sprite bytes in place. Each actor's frame is composited every tick.
    private static func composite(
        _ source: Data,
        sourceWidth: Int,
        sourceHeight: Int,
        atX originX: Int,
        y originY: Int,
        into destination: inout Data,
        width: Int,
        height: Int
    ) {
        guard source.count == sourceWidth * sourceHeight * 4, destination.count >= SceneRasterContext.region(width: width, height: height).byteCount else { return }
        let region = SceneRasterContext.region(width: width, height: height)
        let top = max(0, region.y - originY), bottom = min(sourceHeight, region.y + region.height - originY)
        let left = max(0, region.x - originX), right = min(sourceWidth, region.x + region.width - originX)
        guard top < bottom, left < right else { return }
        let rows = top..<bottom, columns = left..<right
        source.withUnsafeBytes { (source: UnsafeRawBufferPointer) in
            destination.withUnsafeMutableBytes { (destination: UnsafeMutableRawBufferPointer) in
                for y in rows {
                    let sourceRow = y * sourceWidth
                    for x in columns {
                        let src = (sourceRow + x) * 4
                        let alpha = Int(source[src + 3])
                        guard alpha > 0 else { continue }
                        guard let dst = region.offset(x: originX + x, y: originY + y) else { continue }
                        if alpha == 255 {
                            destination[dst] = source[src]
                            destination[dst + 1] = source[src + 1]
                            destination[dst + 2] = source[src + 2]
                        } else {
                            let inverse = 255 - alpha
                            for channel in 0..<3 {
                                destination[dst + channel] = UInt8(
                                    (Int(source[src + channel]) * alpha + Int(destination[dst + channel]) * inverse) / 255
                                )
                            }
                        }
                        destination[dst + 3] = 255
                    }
                }
            }
        }
    }

    private static func drawReticle(
        _ selection: MobileTargetSelection,
        into pixels: inout Data,
        width: Int,
        height: Int, scale: Int = 1
    ) {
        let colour: (UInt8, UInt8, UInt8)
        switch selection.state {
        case .eligible: colour = (116, 255, 26)
        case .alreadyAssigned: colour = (255, 151, 32)
        case .unavailable: colour = (140, 140, 140)
        }
        let centreX = Int((selection.point.x * Double(scale)).rounded())
        let centreY = Int((selection.point.y * Double(scale)).rounded())
        let radius = 8 * scale
        let marks = (-radius...radius).flatMap { offset -> [(Int, Int)] in
            guard abs(offset) >= radius - 2 * scale else { return [] }
            return [
                (centreX + offset, centreY - radius),
                (centreX + offset, centreY + radius),
                (centreX - radius, centreY + offset),
                (centreX + radius, centreY + offset),
            ]
        }
        for (x, y) in marks where (0..<width).contains(x) && (0..<height).contains(y) {
            guard let offset = SceneRasterContext.region(width: width, height: height).offset(x: x, y: y) else { continue }
            pixels[offset] = colour.0
            pixels[offset + 1] = colour.1
            pixels[offset + 2] = colour.2
            pixels[offset + 3] = 255
        }
    }
}
