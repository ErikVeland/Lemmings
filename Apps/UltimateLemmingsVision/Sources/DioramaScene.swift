import CoreGraphics
import ImageIO
import Metal
import LemmingsDiorama
import LemmingsMobileCore
import NxlvKit
import RealityKit
import simd
import SwiftUI
import UIKit

@MainActor
final class DioramaScene: ObservableObject {
    static let toolPlaneDepth: Float = 5
    let root = Entity()
    private let stage = Entity()
    let field = Entity()
    let toolSurface = Entity()
    let console = DioramaConsole()
    private let pointer = Entity()
    private let tableBounce = DirectionalLight()
    private let fanRig = DioramaFanRig()
    private var visibleSection: DioramaSection?
    private var terrain = DioramaTerrain()
    private var authoredVegetation: [Float] = []
    private var authoredTendrils: [DioramaChunkID: [DioramaVegetation.Tendril]] = [:]
    private var terrainColumns: [DioramaTerrainColumn] = []
    private var tribesMacArtwork: Bool?
    private var chunks: [DioramaChunkID: Entity] = [:]
    private var actors: [Int: DioramaFigure] = [:]
    private var vaultPoles: [Int: DioramaVaultPoleRig] = [:]
    private let movingObjects = DioramaMovingObjects()
    private var props: [Entity] = []
    private var lastProps: [MobileDioramaProp] = []
    private var passageMarkers: [MobileDioramaProp] = []
    private var passages: [Passage] = []
    private var hatches: [DioramaLandmarks.Hatch] = []
    private var hazards: [DioramaHazardRig] = []
    private var recentWaterContacts: [LemmingHazardContact] = []
    private let hazardImpacts = DioramaHazardImpacts()
    private let warpEffects = DioramaWarpEffects()
    private var warpRigs: [Int: DioramaWarpRig] = [:]
    private let gadgetEffects = DioramaGadgetEffects()
    private var trapRigs: [Int: DioramaTrapRig] = [:]
    private var buttonRigs: [Int: DioramaButtonRig] = [:]
    private var gateRigs: [Int: DioramaExitGateRig] = [:]
    private var mechanismRigs: [MechanismPlacement] = []
    private var utilityRigs: [Int: DioramaUtilityRig] = [:]
    private var pickups: [Int: Entity] = [:]
    private var tickStartedAt: TimeInterval = 0
    private var tickSpeed = 1.0
    private var ticksPerSecond = 17.0
    private var base: ModelEntity?
    private var tabletopLift: Float = 0
    private var run: UUID?
    var mountedTerrainRun: UUID? { chunks.isEmpty ? nil : run }
    private var previousSection = -1
    private var previousSolid: [UInt8] = []
    private var authoredGround: [UInt8] = []
    private var previousSteel: [UInt8] = []
    private var previousStonerOwners: [Int32]?
    private var terrainMaterials: [DioramaMaterial: PhysicallyBasedMaterial] = [:]
    private var artworkSideMaterial: PhysicallyBasedMaterial?
    private var macTribesSidePatches: [DioramaMacTribesFacade.Kind: RepeatingMacPatch] = [:]
    private var architectureLight: [UInt8] = []
    private var previousRevision = -1
    private var previousTick = 0
    private var playing = false
    private var reducedEffects = false
    private var footing: DioramaFooting?
    private var debris: [TerrainChip] = []
    private var dirtThrows: [ThrownClod] = []
    private let debrisMesh = MeshResource.generateSphere(radius: 0.57)
    private let debrisMaterial = SimpleMaterial(color: UIColor(red: 0.56, green: 0.26, blue: 0.14, alpha: 1),
                                                roughness: 0.98, isMetallic: false)
    private let steelChipMaterial = SimpleMaterial(color: UIColor(red: 0.93, green: 0.72, blue: 0.36, alpha: 1),
                                                   roughness: 0.58, isMetallic: false)
    private let basaltChipMaterial = SimpleMaterial(color: UIColor(red: 0.68, green: 0.57, blue: 0.48, alpha: 1),
                                                    roughness: 0.94, isMetallic: false)
    private var sound = DioramaSound()

    private struct TerrainChip {
        let entity: ModelEntity
        let home: SIMD3<Float>
        let tick: Int
        let outcome: LemmingTerrainContact.Outcome
    }

    private struct ThrownClod {
        let entity: ModelEntity
        let trajectory: DioramaDirtThrow
        let duration: Float
        let angle: Float
        let tick: Int
    }

    private struct MechanismPlacement {
        let rig: DioramaMechanismRig
        let indices: [Int]

        func current(in markers: [MobileDioramaProp]) -> MobileDioramaMechanism? {
            guard let first = indices.first, var result = markers[first].mechanism else { return nil }
            for index in indices.dropFirst() {
                guard let candidate = markers[index].mechanism, candidate.phase == .cycling else { continue }
                if result.phase != .cycling || (candidate.contact?.tick ?? -1) >= (result.contact?.tick ?? -1) {
                    result = candidate
                }
            }
            return result
        }
    }

    private struct Passage {
        let marker: MobileDioramaProp
        let centre: SIMD2<Float>
        let halfWidth: Float
        let height: Float
        let bend: Float
        let supports: [SIMD2<Float>]

        var clearance: DioramaPassageClearance {
            if marker.kind == .hatch {
                return .init(columns: (centre.x - halfWidth - 1)...(centre.x + halfWidth + 1),
                             rows: (centre.y - height - 1)...(centre.y + 8), back: -10)
            }
            return .init(columns: (centre.x - halfWidth - max(0, -bend) - 2)...(centre.x + halfWidth + max(0, bend) + 2),
                         rows: (centre.y - height - 2)...(centre.y - 1.2), back: -24)
        }
    }

    init() {
        root.addChild(stage)
        root.addChild(console.root)
        stage.addChild(field)
        let window = DirectionalLight()
        window.name = DioramaRoomRig.keyLightName
        window.light.color = UIColor(red: 1, green: 0.87, blue: 0.70, alpha: 1)
        window.light.intensity = 4100
        window.shadow = .init(maximumDistance: 1.3, depthBias: 2.5)
        window.look(at: [0, 0.11, 0], from: [-0.82, 0.98, 0.60], relativeTo: nil)
        root.addChild(window)
        tableBounce.light.color = UIColor(red: 0.98, green: 0.89, blue: 0.79, alpha: 1)
        tableBounce.light.intensity = 680
        tableBounce.look(at: [0, 0.16, 0], from: [0.32, 0.11, 0.60], relativeTo: nil)
        tableBounce.isEnabled = false
        root.addChild(tableBounce)
        toolSurface.components.set(InputTargetComponent(allowedInputTypes: .indirect))
        pointer.addChild(Self.box([5, 0.6, 0.75], color: .systemYellow))
        pointer.addChild(Self.box([0.6, 5, 0.75], color: .systemYellow))
        stage.position.y = -0.13
        for material in DioramaMaterial.allCases {
            terrainMaterials[material] = Self.makeTerrainMaterial(material)
        }
    }

    var windowBounds: BoundingBox?
    var hasUsableWindowBounds: Bool {
        guard let bounds = windowBounds else { return false }
        return bounds.extents.x.isFinite && bounds.extents.y.isFinite
            && bounds.extents.x > 0 && bounds.extents.y > 0
    }

    private func positionStage(scale desiredScale: Float, yaw: Float, onTable: Bool) {
        if let bounds = windowBounds, let section = visibleSection,
           hasUsableWindowBounds {
            let width = (Float(section.width) + 24) * abs(cos(yaw)) + 68 * abs(sin(yaw))
            let height = Float(section.height) + 40
            let scale = min(desiredScale, bounds.extents.x * 0.9 / width, bounds.extents.y * 0.85 / height)
            stage.scale = .init(repeating: scale)
            stage.position = [bounds.center.x, bounds.center.y - 10 * scale, 0]
        } else {
            let height = Float(visibleSection?.height ?? 0)
            // Keep the default tall model readable at table distance, while
            // preserving the user's Smaller/Larger adjustment and the ground anchor.
            let normalisedScale = onTable && height > 260 ? desiredScale * 260 / height : desiredScale
            stage.scale = .init(repeating: normalisedScale)
            stage.position.y = onTable ? tabletopLift * normalisedScale : -0.13
        }
        stage.orientation = .init(angle: yaw, axis: [0, 1, 0])
    }

    func update(_ play: DioramaPlay, onTable: Bool, reducedEffects: Bool) {
        root.isEnabled = play.session != nil
        console.root.isEnabled = play.session != nil
        if !console.isViewAnchored { console.root.position = [0, -0.235, 0.24] }
        positionStage(scale: 0.00225 * play.scale, yaw: play.yaw, onTable: onTable)
        guard let session = play.session else { return }
        let isPlaying = !play.paused
        let tribes = session as? Lemmings2MobileSession
        let artworkChanged = tribesMacArtwork != tribes?.dioramaUsesMacArtwork
        guard run != play.runID || previousSection != play.section || previousRevision != play.revision
                || playing != isPlaying || self.reducedEffects != reducedEffects || artworkChanged else { return }
        guard let map = session.dioramaTerrain else { return }
        tribesMacArtwork = tribes?.dioramaUsesMacArtwork
        tableBounce.isEnabled = map.style == 1
        playing = isPlaying
        self.reducedEffects = reducedEffects
        tickStartedAt = play.tickStartedAt
        tickSpeed = play.tickSpeed
        ticksPerSecond = session.ticksPerSecond
        let fraction = tickFraction
        let pageChanged = run != play.runID || previousSection != play.section || artworkChanged
        let section = DioramaSection(width: map.width, height: map.height, index: play.section)
        visibleSection = section
        let left = section.x, top = section.y
        let tick = play.snapshot?.tick ?? 0
        let width = section.width, height = section.height
        let world = session.dioramaDynamics
        let classicTribesTiles = tribes?.dioramaClassicTribesTiles ?? []
        let tribesColumns = map.width / 16
        let hasClassicTiles = !classicTribesTiles.isEmpty && map.width.isMultiple(of: 16)
            && map.height.isMultiple(of: 8) && classicTribesTiles.count == tribesColumns * (map.height / 8)
        if pageChanged {
            terrain = DioramaTerrain()
            previousSolid = []
            terrainColumns = hasClassicTiles ? DioramaTerrainColumn.recognizeClassicTribes(
                tiles: classicTribesTiles, width: map.width, height: map.height, solid: map.initialSolid)
                .filter { $0.extentColumns.overlaps(left...(left + width)) && $0.rows.overlaps(top...(top + height)) }
                .map { $0.offset(x: -left, y: -top) } : []
            authoredGround = (top..<(top + height)).flatMap { row in
                let start = row * map.width + left
                return map.initialSolid[start..<(start + width)]
            }
            authoredVegetation = DioramaVegetation.thickness(width: map.width, height: map.height,
                solid: map.initialSolid, artwork: map.artwork, columns: left..<(left + width), rows: top..<(top + height),
                protected: map.steel)
            let tendrils = DioramaVegetation.decorations(width: map.width, height: map.height,
                solid: map.initialSolid, artwork: map.artwork, columns: left..<(left + width), rows: top..<(top + height))
            authoredTendrils = Dictionary(grouping: tendrils) {
                .init(x: $0.anchor.x / DioramaTerrain.chunkSize, y: $0.anchor.y / DioramaTerrain.chunkSize)
            }
            previousSteel = []
            previousStonerOwners = nil
            if !map.artwork.isEmpty {
                let tribesFacade = hasClassicTiles && tribes?.dioramaUsesMacArtwork == true
                    ? play.macTerrainArtwork.flatMap { DioramaMacTribesFacade.make(map: map, tiles: classicTribesTiles,
                                                                                    artwork: $0, section: section) } : nil
                architectureLight = []
                if hasClassicTiles {
                    // Geometry is registered to the exact displayed facade. Average each 2×2
                    // Macintosh sample's luminance without moving the authored 1× alpha mask.
                    if let facade = tribesFacade, facade.count == width * height * 16 {
                        architectureLight = (0..<(width * height)).map { i in
                            let x = i % width, y = i / width
                            var total = 0
                            for dy in 0..<2 { for dx in 0..<2 {
                                let offset = ((y * 2 + dy) * width * 2 + x * 2 + dx) * 4
                                if facade[offset + 3] != 0 {
                                    total += (54 * Int(facade[offset]) + 183 * Int(facade[offset + 1]) + 19 * Int(facade[offset + 2])) / 256
                                }
                            }}
                            return UInt8(total / 4)
                        }
                    } else if map.artwork.count == map.width * map.height * 4 {
                        architectureLight = (0..<(width * height)).map { i in
                            let x = left + i % width, y = top + i / width
                            let offset = (y * map.width + x) * 4
                            return map.artwork[offset + 3] == 0 ? 0 : UInt8((54 * Int(map.artwork[offset]) + 183 * Int(map.artwork[offset + 1]) + 19 * Int(map.artwork[offset + 2])) / 256)
                        }
                    }
                }
                macTribesSidePatches = [:]
                if tribesFacade != nil, let artwork = play.macTerrainArtwork {
                    for kind: DioramaMacTribesFacade.Kind in [.rock, .masonry, .ashlar, .shaft, .capital, .wood, .steel] {
                        guard let patch = DioramaMacTribesFacade.materialPatch(kind, artwork: artwork),
                              let image = Self.makeImage(patch.rgba, width: patch.width, height: patch.height),
                              let texture = try? TextureResource(image: image, options: .init(semantic: .color)) else { continue }
                        var finish = Self.makeTerrainMaterial(kind == .steel ? .steel : .artwork)
                        finish.baseColor = .init(texture: .init(texture, sampler: Self.depthTerrainSampler))
                        finish.roughness = .init(floatLiteral: kind == .steel ? 0.55 : 0.88)
                        if kind == .rock || kind == .masonry || kind == .ashlar || kind == .capital {
                            if let normal = Self.sandstoneNormal { finish.normal = .init(texture: normal) }
                        }
                        macTribesSidePatches[kind] = .init(material: finish, width: Float(patch.width) / 2, height: Float(patch.height) / 2)
                    }
                }
                let sourceMaterial = Self.makeSourceMaterial(map, section: section, sectionRGBA: tribesFacade)
                for material in DioramaMaterial.allCases where material.usesTerrainArtwork {
                    terrainMaterials[material] = sourceMaterial
                }
                let smoothWood = Self.makeSourceMaterial(map, section: section, smoothDetail: true, sectionRGBA: tribesFacade)
                for material in DioramaMaterial.allCases where material.roundsAuthoredOutline {
                    terrainMaterials[material] = smoothWood
                }
                artworkSideMaterial = Self.artworkStone(map, section: section)
            } else {
                terrainMaterials[.artwork] = Self.makeTerrainMaterial(.artwork)
                artworkSideMaterial = nil
                macTribesSidePatches = [:]
                architectureLight = []
            }
            field.children.removeAll()
            chunks = [:]
            actors = [:]
            vaultPoles = [:]
            debris = []
            dirtThrows = []
            props = []
            lastProps = []
            hatches = []
            hazards = []
            hazardImpacts.reset()
            warpEffects.reset()
            gadgetEffects.reset()
            base?.removeFromParent()
            let lowestTerrain = DioramaTerrain.supportRow(solid: map.initialSolid, width: map.width,
                columns: left..<(left + width), rows: top..<(top + height))
            let floor = lowestTerrain + session.dioramaUndersideClearance
            let toe = Float(height) / 2 - Float(floor - top + 1)
            let slabHeight: Float = 4.4
            let embed: Float = 0.32
            let newBase = DioramaCraft.box([Float(width) + 16, slabHeight, 64], DioramaCraft.slate, radius: 1.10)
            newBase.name = "diorama-base"
            newBase.position = [0, toe - slabHeight / 2 + embed, -17]
            Self.mountLowestShelves(on: newBase, section: section, map: map, floor: floor, slabHeight: slabHeight)
            Self.mountSuspendedTerrain(on: newBase, section: section, map: map, slabHeight: slabHeight)
            tabletopLift = slabHeight - toe - embed
            newBase.components.set(GroundingShadowComponent(castsShadow: true, receivesShadow: true,
                                                                  fadeBehaviorNearPhysicalObjects: .fade))
            stage.addChild(newBase)
            base = newBase
            toolSurface.position = [Float(width) / 2, -Float(height) / 2, Self.toolPlaneDepth]
            toolSurface.components.set(CollisionComponent(shapes: [.generateBox(size: [Float(width), Float(height), 0.2])]))
            field.addChild(toolSurface)
            field.addChild(pointer)
            field.addChild(fanRig.root)
            movingObjects.reset(world, in: section)
            field.addChild(movingObjects.root)
            field.addChild(hazardImpacts.root)
            field.addChild(warpEffects.root)
            field.addChild(gadgetEffects.root)
            field.position = [-Float(width) / 2, Float(height) / 2, 0]
        }
        if pageChanged {
            positionStage(scale: 0.00225 * play.scale, yaw: play.yaw, onTable: onTable)
        }
        toolSurface.isEnabled = play.pointerTool != nil
        pointer.isEnabled = toolSurface.isEnabled && play.pointerTool != .fan && section.contains(play.pointer)
        pointer.position = [Float(play.pointer.x) - Float(left), Float(top) - Float(play.pointer.y), 5.3]
        fanRig.update(world.fan, hover: play.pointerTool == .fan ? play.pointer : nil, in: section)
        let gusts = (world.fan?.drafts ?? []).reduce(into: [Int: SIMD2<Float>]()) { gusts, draft in
            if case let .lemming(id, _) = draft.target { gusts[id] = [Float(draft.force.x), -Float(draft.force.y)] }
        }
        movingObjects.update(world, in: section, tick: tick, playing: playing,
                             showControls: play.pointerTool == .machine || play.pointerTool == .aim)
        let allActors = session.dioramaActors
        let hazardContacts = session.dioramaHazardContacts
        recentWaterContacts = hazardContacts.filter { $0.kind != .fire }
        // Retain the original engine waterline for the entire drowning pose; an
        // impact impulse itself still expires after its normal short interval.
        let isChronicles = session is Lemmings3MobileSession
        let markers = session.dioramaProps(in: section.bounds).filter { !isChronicles || $0.kind != .pickup }
        let waterProps = markers.filter { $0.kind == .water }
        var drowningSurfaces: [Int: Int] = [:]
        var flails: [DioramaHazardImpacts.Flail] = []
        for actor in allActors where actor.action.lowercased() == "drowning" {
            let surface = hazardContacts.last(where: { $0.lemmingID == actor.id && $0.kind != .fire && $0.tick <= tick })?.surfaceY
                ?? waterProps.first(where: { $0.contact.minX - 2 <= actor.foot.x && actor.foot.x <= $0.contact.maxX + 2
                    && $0.contact.minY - 6 <= actor.foot.y && actor.foot.y <= $0.contact.maxY + 8 }).map { Int($0.contact.minY) }
            guard let surface else { continue }
            drowningSurfaces[actor.id] = surface
            let flailFrames = isChronicles ? [13, 30, 44] : session is ClassicMobileSession ? [5, 10, 14] : [3, 7, 10]
            if flailFrames.contains(actor.animationFrame),
               !hazardContacts.contains(where: { $0.lemmingID == actor.id && $0.kind == .waterDistress && $0.tick == tick }) {
                flails.append(.init(lemmingID: actor.id, tick: tick, x: Int(actor.foot.x), y: Int(actor.foot.y),
                                    surfaceY: surface, facing: actor.direction))
            }
        }
        hazardImpacts.update(hazardContacts, flailing: flails, in: section, tick: tick, rate: Float(ticksPerSecond))
        let hazardByActor = hazardContacts.reduce(into: [Int: LemmingHazardContact]()) { recent, contact in
            if contact.tick <= tick && (Float(tick) - Float(contact.tick)) / Float(ticksPerSecond) < 0.22 {
                recent[contact.lemmingID] = contact
            }
        }
        let warpCues = session.dioramaWarpCues
        warpEffects.update(warpCues, sites: markers.compactMap(\.warp), in: section, tick: tick)
        gadgetEffects.update(session.dioramaGadgetCues, in: section, tick: tick)
        let warpReleases = warpCues.reduce(into: [Int: Int]()) { releases, cue in
            if cue.phase == .release && (0..<2).contains(tick - cue.tick) { releases[cue.lemmingID] = cue.tick }
        }
        let newPassageMarkers = markers.filter { $0.kind == .hatch || $0.kind == .exit }
        let passagesChanged = pageChanged || !Self.placementsMatch(passageMarkers, newPassageMarkers)
        if passagesChanged {
            passages = newPassageMarkers.map { Self.passage($0, in: map, left: left, top: top) }
            passageMarkers = newPassageMarkers
        }
        // NeoLemmix advances the Digger artwork one frame ahead of the terrain cut.
        let diggerFrameOffset = session is NeoLemmixMobileSession ? 1 : 0
        let terrainEngine: DioramaTerrainWorkMotion.Engine? = switch session {
        case is ClassicMobileSession: .classic
        case is Lemmings2MobileSession: .tribes
        case is NeoLemmixMobileSession: .neoLemmix
        default: nil
        }
        if reducedEffects || !playing || tick < previousTick {
            for clod in dirtThrows { clod.entity.removeFromParent() }
            dirtThrows.removeAll()
            for chip in debris { chip.entity.removeFromParent() }
            debris.removeAll()
        }
        let terrainContacts = session.dioramaTerrainContacts
        let strokes = terrainContacts.reduce(into: [Int: LemmingTerrainContact]()) { latest, stroke in
            if stroke.tick == tick && latest[stroke.lemmingID]?.outcome != .steel {
                latest[stroke.lemmingID] = stroke
            }
        }
        updateTerrainEffects(at: tick, fraction: fraction)
        let contactEffects = playing && !reducedEffects && !pageChanged ? terrainContacts.filter {
            $0.tick > previousTick && $0.tick <= tick && $0.x >= left && $0.x < left + width
                && $0.y >= top && $0.y < top + height
        } : []
        var chipCells = Set<Int>()
        for stroke in contactEffects where stroke.action != "stoneFinish" {
            guard Float(tick - stroke.tick) + fraction < Self.chipLifetime(stroke.outcome) else { continue }
            if debris.count >= 14 { debris.removeFirst().entity.removeFromParent() }
            addDebris(x: stroke.x - left, y: stroke.y - top, tick: stroke.tick, outcome: stroke.outcome,
                      basalt: map.style == 1 && stroke.action == "bashing" && stroke.outcome == .cut,
                      name: "terrain-contact-\(stroke.lemmingID)-\(stroke.tick)-\(stroke.outcome.rawValue)")
            if stroke.outcome != .steel { chipCells.insert(stroke.y * map.width + stroke.x) }
        }
        let canEmitTerrainDiff = playing && !reducedEffects && !pageChanged && tick - previousTick == 1
        if passagesChanged || map.solid != previousSolid || map.steel != previousSteel || map.stonerOwners != previousStonerOwners {
            var solid: [UInt8] = []
            var materials: [DioramaMaterial] = []
            solid.reserveCapacity(width * height)
            materials.reserveCapacity(width * height)
            let ice = map.ice.filter { $0.maxX > Double(left) && $0.minX < Double(left + width)
                && $0.maxY > Double(top) && $0.minY < Double(top + height) }
            for y in top..<(top + height) {
                let icyRow = ice.filter { $0.minY <= Double(y) && Double(y) < $0.maxY }
                for x in left..<(left + width) {
                    let i = y * map.width + x
                    let cell = map.solid[i]
                    if canEmitTerrainDiff, debris.count < 14, previousSolid.indices.contains(i),
                       (cell == 0) != (previousSolid[i] == 0), !chipCells.contains(i),
                       (map.stonerOwners?[i] ?? 0) == 0 {
                        let added = cell != 0
                        if (x + y * 3) % (added ? 3 : 7) == 0 {
                            addDebris(x: x - left, y: y - top, tick: tick, outcome: added ? .place : .cut)
                        }
                    }
                    solid.append(cell)
                    let frozen = icyRow.contains { $0.minX <= Double(x) && Double(x) < $0.maxX }
                    let tileMaterial = hasClassicTiles ? DioramaTerrainColumn.classicTribesMaterial(
                        tile: classicTribesTiles[(y / 8) * tribesColumns + x / 16]) : nil
                    materials.append(Self.material(at: i, solid: cell, frozen: frozen, in: map,
                                                   rigidTribesSteel: tribes != nil, tribesTileMaterial: tileMaterial))
                }
            }
            footing = DioramaFooting(width: width, height: height, solid: solid)
            let sectionPassages = passages.map(\.clearance).filter {
                $0.columns.overlaps(0...Float(width)) && $0.rows.overlaps(-8...Float(height + 8))
            }
            var exterior: DioramaExterior = [.top]
            if left == 0 { exterior.insert(.left) }
            if left + width == map.width { exterior.insert(.right) }
            let changes = terrain.update(width: width, height: height, solid: solid, material: materials,
                                         passages: sectionPassages, authoredSolid: authoredGround, columns: terrainColumns,
                                         vegetation: authoredVegetation, exterior: exterior, architectureLight: architectureLight)
            for (id, chunk) in changes {
                chunks.removeValue(forKey: id)?.removeFromParent()
                guard !chunk.faces.isEmpty else { continue }
                let entity = Self.makeTerrainMesh(chunk, materials: terrainMaterials, artworkSide: artworkSideMaterial,
                                                  width: width, height: height,
                                                  macPatches: macTribesSidePatches, tribesTiles: classicTribesTiles,
                                                  tribesColumns: tribesColumns, originX: left, originY: top)
                DioramaTerrainDetails.add(to: entity, chunk: chunk, section: section, map: map,
                                          terrain: terrain, visibleSolid: solid, authoredTendrils: authoredTendrils[id] ?? [])
                field.addChild(entity)
                chunks[id] = entity
            }
            previousSolid = map.solid
            previousSteel = map.steel
            previousStonerOwners = map.stonerOwners
        }
        if !isChronicles {
            var lastThrowTick: [Int: Int] = [:]
            for stroke in contactEffects where stroke.action == "digging" && stroke.outcome == .cut {
                guard lastThrowTick[stroke.lemmingID] != stroke.tick,
                      let side = DioramaDiggerStroke.releaseSide(frame: stroke.frame - diggerFrameOffset) else { continue }
                lastThrowTick[stroke.lemmingID] = stroke.tick
                let foot = stroke.tick == tick ? allActors.first { $0.id == stroke.lemmingID }?.foot : nil
                let x = Float(foot?.x ?? Double(stroke.x)) - Float(left)
                let y = Float(top) - Float(foot?.y ?? Double(stroke.y))
                tossDirt(at: [x, y], side: side, tick: stroke.tick)
            }
        }
        if pageChanged || !Self.placementsMatch(lastProps, markers) {
            for prop in props { prop.removeFromParent() }
            hatches = []
            hazards = []
            pickups = [:]
            warpRigs = [:]
            trapRigs = [:]
            buttonRigs = [:]
            gateRigs = [:]
            mechanismRigs = []
            utilityRigs = [:]
            props = markers.enumerated().compactMap { index, marker in
                let rect = marker.bounds
                if let warp = marker.warp {
                    guard section.bounds.contains(warp.anchor) else { return nil }
                    let rig = DioramaWarpRig(warp, bounds: rect, in: section)
                    warpRigs[index] = rig
                    field.addChild(rig.root)
                    return rig.root
                }
                if let utility = marker.utility {
                    guard let rig = DioramaUtilityRig(utility, bounds: marker.contact, in: section) else { return nil }
                    utilityRigs[index] = rig
                    field.addChild(rig.root)
                    return rig.root
                }
                let footprint = marker.trap != nil || marker.button != nil ? marker.contact : rect
                guard footprint.maxX >= Double(left), footprint.minX < Double(left + width),
                      footprint.maxY >= Double(top), footprint.minY < Double(top + height) else { return nil }
                let entity: Entity
                if marker.kind == .water || marker.kind == .fire {
                    guard let hazard = DioramaHazardRig(marker, section: section) else { return nil }
                    hazards.append(hazard)
                    entity = hazard.entity
                } else if let trap = marker.trap {
                    let foot = Self.landmarkFoot(in: marker.contact, map: map)
                    let rig = DioramaTrapRig(trap, marker: marker, foot: foot, in: section)
                    trapRigs[index] = rig
                    field.addChild(rig.root)
                    return rig.root
                } else if let button = marker.button {
                    let foot = Self.landmarkFoot(in: marker.contact, map: map)
                    let rig = DioramaButtonRig(button, contact: marker.contact, foot: foot, in: section)
                    buttonRigs[index] = rig
                    field.addChild(rig.root)
                    return rig.root
                } else if let mechanism = marker.mechanism {
                    let members = mechanism.kind == .trampoline ? markers.indices.filter {
                        markers[$0].mechanism?.kind == .trampoline && markers[$0].contact == marker.contact
                    } : [index]
                    guard members.first == index else { return nil }
                    let rig = DioramaMechanismRig(mechanism, bounds: marker.contact, in: section)
                    mechanismRigs.append(.init(rig: rig, indices: members))
                    field.addChild(rig.root)
                    return rig.root
                } else if let passage = passages.first(where: { $0.marker.hasSamePlacement(as: marker) }) {
                    if marker.kind == .hatch {
                        let hatch = DioramaLandmarks.hatch(halfWidth: passage.halfWidth, height: passage.height,
                                                         supports: passage.supports, opening: marker.hatchOpening,
                                                         finish: .sample(in: map, around: marker.bounds, chronicles: isChronicles))
                        hatches.append(hatch)
                        entity = hatch.entity
                        entity.position = [passage.centre.x, -passage.centre.y, DioramaExitPassage.walkingDepth]
                    } else {
                        entity = DioramaLandmarks.exit(mouth: passage.halfWidth, height: passage.height, bend: passage.bend)
                        entity.position = [passage.centre.x, -passage.centre.y,
                                           DioramaExitPassage.walkingDepth - DioramaExitPassage.thresholdDepth]
                        if let gate = marker.gate {
                            let rig = DioramaExitGateRig(gate, halfWidth: passage.halfWidth, height: passage.height)
                            entity.addChild(rig.root)
                            gateRigs[index] = rig
                        }
                    }
                } else {
                    let prop = Self.prop(marker, x: left, y: top)
                    entity = prop.root
                    pickups[index] = prop.pickup
                }
                entity.name = "landmark-\(marker.kind.rawValue)"
                field.addChild(entity)
                return entity
            }
        }
        lastProps = markers
        let visible = allActors.filter {
            let point = $0.magnoBoots?.contact ?? $0.foot
            return $0.isVisible && point.x >= Double(left) && point.x < Double(left + width)
                && point.y >= Double(top - 32) && point.y < Double(top + height + 18)
        }
        let visibleIDs = Set(visible.map(\.id))
        for id in actors.keys.filter({ !visibleIDs.contains($0) }) {
            actors.removeValue(forKey: id)?.root.removeFromParent()
        }
        let assignment = Dictionary(uniqueKeysWithValues: play.candidates.map { ($0.id, $0.assignment) })
        let exits = passages.filter { $0.marker.kind == .exit }
        let tunnelWorkers = visible.filter {
            $0.action.lowercased() == "bashing"
                && terrain.hasExcavatedRoof(x: Int($0.foot.x) - left, above: Int($0.foot.y) - top)
        }
        let poleGrips = updateVaultPoles(allActors, in: section)
        let valveGrips = mechanismRigs.reduce(into: [Int: DioramaMechanismRig.ValveGrip]()) { grips, placement in
            if let mechanism = placement.current(in: markers), let grip = placement.rig.grip(for: mechanism) {
                grips[grip.turn.actorID] = grip
            }
        }
        let contacts = reducedEffects ? [:] : DioramaPuppetCompany.contacts(for: visible.map {
            let action = $0.action.lowercased()
            return DioramaPuppetCompany.Member(id: $0.id,
                point: [Float($0.foot.x) - Float(left), Float(top) - Float($0.foot.y)],
                available: !$0.isZombie && (DioramaPuppetAction.usesGait(action) || action == "blocking"))
        }, footing: footing)
        for (index, actor) in visible.enumerated() {
            let figure: DioramaFigure
            if let existing = actors[actor.id] { figure = existing }
            else {
                figure = DioramaFigure(id: actor.id, lemmix: play.usesLemmixArtwork)
                field.addChild(figure.root)
                actors[actor.id] = figure
            }
            let aisleDepth: Float
            if tunnelWorkers.contains(where: { $0.id == actor.id }) {
                let shelfFront = terrain.frontDepth(x: Float(actor.foot.x) - Float(left),
                                                    y: Float(actor.foot.y) - Float(top) + 0.5)
                aisleDepth = min(2.4, max(0, shelfFront - DioramaExitPassage.walkingDepth - 0.75))
            } else if DioramaPuppetAction.usesGait(actor.action.lowercased()),
               tunnelWorkers.contains(where: { worker in
                   abs(worker.foot.y - actor.foot.y) <= 2
                       && (-13...4).contains((actor.foot.x - worker.foot.x) * Double(worker.direction))
               }) {
                aisleDepth = -6.4
            } else { aisleDepth = 0 }
            figure.update(actor, x: left, y: top, tick: tick, interval: Float(1 / session.ticksPerSecond),
                playing: playing, fraction: fraction, footing: footing, exitRoute: Self.exitRoute(for: actor, within: exits),
                diggerFrameOffset: Float(diggerFrameOffset), terrainEngine: terrainEngine, terrainContact: strokes[actor.id],
                hazardContact: hazardByActor[actor.id], drowningSurfaceY: drowningSurfaces[actor.id], warpReleaseTick: warpReleases[actor.id], valve: valveGrips[actor.id],
                poleGrip: poleGrips[actor.id], gust: gusts[actor.id] ?? .zero,
                state: actor.isDioramaTargetable ? assignment[actor.id] : nil,
                focused: actor.isDioramaTargetable && play.selectedActor == actor.id,
                confirmed: actor.isDioramaTargetable && play.lastAssignment == actor.id
                    && play.lastAssignmentTick.map { tick >= $0 && tick - $0 < 3 } == true,
                reducedEffects: reducedEffects, contact: contacts[actor.id], aisleDepth: aisleDepth,
                detailed: visible.count < 24 || play.selectedActor == actor.id,
                simulateCloth: !reducedEffects && (index < 16 || play.selectedActor == actor.id))
        }
        if previousRevision != play.revision, !pageChanged, play.sound, play.tabletop == onTable {
            sound.play(play.soundCues(after: previousRevision), in: field, left: left, top: top)
        }
        run = play.runID
        previousSection = play.section
        previousRevision = play.revision
        previousTick = tick
        movingObjects.draw(fraction: fraction, playing: playing, reducedMotion: reducedEffects)
        fanRig.draw(fraction: playing ? fraction : 0, reducedMotion: reducedEffects)
        updateLandmarks(fraction: fraction)
        updateTerrainEffects(at: tick, fraction: fraction)
    }

    private static func placementsMatch(_ lhs: [MobileDioramaProp], _ rhs: [MobileDioramaProp]) -> Bool {
        lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { $0.hasSamePlacement(as: $1) }
    }

    private func updateVaultPoles(_ actors: [MobileDioramaActor], in section: DioramaSection) -> [Int: SIMD3<Float>] {
        var active: Set<Int> = []
        var grips: [Int: SIMD3<Float>] = [:]
        let bounds = section.bounds
        for actor in actors where actor.isVisible {
            guard let vault = actor.vault, vault.points.contains(where: { bounds.contains($0) }) else { continue }
            active.insert(actor.id)
            let rig: DioramaVaultPoleRig
            if let existing = vaultPoles[actor.id] { rig = existing }
            else {
                rig = .init(actorID: actor.id)
                vaultPoles[actor.id] = rig
                field.addChild(rig.root)
            }
            grips[actor.id] = rig.draw(vault, in: section, reducedMotion: reducedEffects)
        }
        for id in vaultPoles.keys.filter({ !active.contains($0) }) {
            vaultPoles.removeValue(forKey: id)?.root.removeFromParent()
        }
        return grips
    }

    private static func exitRoute(for actor: MobileDioramaActor, within exits: [Passage]) -> DioramaFigure.ExitRoute? {
        guard actor.action.lowercased() == "exiting" else { return nil }
        let x = actor.foot.x, y = actor.foot.y
        func distance(_ passage: Passage) -> Double {
            let contact = passage.marker.contact
            return abs(contact.midX - x) + 2 * abs(contact.midY - y)
        }
        let match = exits.filter { passage in
            let contact = passage.marker.contact
            return x >= contact.minX - 3 && x <= contact.maxX + 3
                && y >= contact.minY - 4 && y <= contact.maxY + 4
        }.min { distance($0) < distance($1) }
        return match.map { .init(centre: [$0.centre.x, -$0.centre.y], bend: $0.bend) }
    }

    private static func passage(_ marker: MobileDioramaProp, in map: MobileDioramaTerrain,
                                left: Int, top: Int) -> Passage {
        func solid(_ x: Int, _ y: Int) -> Bool {
            (0..<map.width).contains(x) && (0..<map.height).contains(y) && map.initialSolid[y * map.width + x] != 0
        }
        let centre = Float(marker.contact.midX)
        let column = Int(centre.rounded())
        if marker.kind == .hatch {
            let foot = Float(marker.bounds.maxY)
            let height = max(12, Float(marker.bounds.height))
            let halfWidth = max(7, min(10, Float(marker.bounds.width) * 0.34))
            let supports: [SIMD2<Float>] = [Float(-1), 1].map { side in
                let x = side * (halfWidth + (side < 0 ? 4.7 : 3))
                let anchorColumn = Int((centre + x).rounded())
                let topRow = Int(foot - height)
                if let ceiling = ((topRow - 42)...topRow).reversed().first(where: { solid(anchorColumn, $0) }) {
                    return [x, foot - Float(ceiling) - 0.4]
                }
                let start = Int(foot) + 3
                let ground = (start..<max(start, map.height)).first { solid(anchorColumn, $0) } ?? (map.height - 1)
                return [x, foot - Float(ground) + 0.4]
            }
            return .init(marker: marker, centre: [centre - Float(left), foot - Float(top)],
                         halfWidth: halfWidth, height: height, bend: 0, supports: supports)
        }
        let contact = marker.contact
        let foot = landmarkFoot(in: contact, map: map)
        let halfWidth = max(7.6, min(17, Float(marker.bounds.width) * 0.275), Float(contact.width) * 0.5 + 3.2)
        let height = max(17, min(24, Float(marker.bounds.height)))
        let y = Int(foot)
        func openSide(_ side: Int) -> Int {
            (1...12).reduce(0) { $0 + (solid(column + side * 12, y - $1) ? 0 : 1) }
        }
        let leftClearance = openSide(-1), rightClearance = openSide(1)
        let bend: Float = (leftClearance > rightClearance ? -1 : 1) * DioramaExitPassage.bendDistance
        return .init(marker: marker, centre: [centre - Float(left), foot - Float(top)],
                     halfWidth: halfWidth, height: height, bend: bend, supports: [])
    }

    private static func landmarkFoot(in contact: MobileRect, map: MobileDioramaTerrain) -> Float {
        let column = Int(contact.midX.rounded())
        guard (0..<map.width).contains(column) else { return Float(contact.midY) }
        let rows = (Int(contact.minY.rounded(.down)) - 2)...(Int(contact.maxY.rounded(.up)) + 3)
        let surface = rows.filter { y in
            (0..<map.height).contains(y) && map.initialSolid[y * map.width + column] != 0
                && (y == 0 || map.initialSolid[(y - 1) * map.width + column] == 0)
        }.min { abs(Double($0) - contact.midY) < abs(Double($1) - contact.midY) }
        return Float(surface.map(Double.init) ?? contact.midY)
    }

    private static func mountLowestShelves(on slab: Entity, section: DioramaSection, map: MobileDioramaTerrain,
                                          floor: Int, slabHeight: Float) {
        let rows = section.y..<(section.y + section.height)
        for fraction: Float in [0.12, 0.50, 0.86] {
            let localX = Int(Float(section.width) * fraction)
            let start = section.x + max(0, localX - 3)
            let end = section.x + min(section.width, localX + 4)
            let row = DioramaTerrain.supportRow(solid: map.initialSolid, width: map.width, columns: start..<end, rows: rows)
            let gap = Float(floor - row)
            guard (2...28).contains(gap) else { continue }
            let reach = min(17, 7.1 + gap * 0.53)
            let slant: Float = fraction < 0.5 ? -1 : 1
            var foot = DioramaCraftMesh()
            foot.loft([(-0.28, slant * 1.9, reach, 7.2), (gap * 0.23, slant * 1.1, reach * 0.86, 6.2),
                       (gap * 0.49, slant * 0.3, reach * 0.63, 5.2),
                       (gap * 0.76, -slant, reach * 0.69, 4.8),
                       (gap + 0.7, -slant * 1.7, reach * 0.76, 4.6)], sides: 11)
            if let mesh = foot.resource() {
                let support = DioramaCraft.form(mesh, DioramaCraft.clay,
                    at: [Float(localX) - Float(section.width) / 2, slabHeight / 2, 3.2])
                slab.addChild(support)
            }
        }
    }

    private static func mountSuspendedTerrain(on slab: Entity, section: DioramaSection,
                                               map: MobileDioramaTerrain, slabHeight: Float) {
        let anchors = DioramaTerrain.suspendedAnchors(solid: map.initialSolid, width: map.width, height: map.height)
        for anchor in anchors where (section.x..<(section.x + section.width)).contains(anchor.x)
            && (section.y..<(section.y + section.height)).contains(anchor.y) {
            let x = Float(anchor.x - section.x) - Float(section.width) / 2
            let y = Float(section.height) / 2 - Float(anchor.y - section.y) - slab.position.y
            guard y > 24 else { continue }
            let foot: Float = -16
            let reach = -5 - slab.position.z
            let lean: Float = x < 0 ? -5 : 5
            var pipe = DioramaCraftMesh()
            pipe.tube([[x + lean, slabHeight / 2 - 0.2, foot], [x + lean, y * 0.64, foot],
                       [x + lean * 0.74, y * 0.88, foot + 2], [x + lean * 0.24, y - 2, foot + 9],
                       [x, y, reach]], radii: [1.30, 1.20, 1.12, 1.04, 0.92], sides: 9)
            if let mesh = pipe.resource() { slab.addChild(DioramaCraft.form(mesh, DioramaCraft.iron)) }
            slab.addChild(DioramaCraft.box([7.5, 0.75, 6.8], DioramaCraft.iron, radius: 0.45,
                                          at: [x + lean, slabHeight / 2 - 0.08, foot]))
        }
    }

    func advance(deltaTime: TimeInterval) {
        let elapsed = Float(min(0.05, max(0, deltaTime)))
        let fraction = tickFraction
        for figure in actors.values {
            figure.advanceConfirmation(elapsed)
            if playing { figure.advance(min(0.10, elapsed * Float(tickSpeed)), fraction: fraction) }
        }
        guard playing else { return }
        movingObjects.draw(fraction: fraction, playing: playing, reducedMotion: reducedEffects)
        fanRig.draw(fraction: fraction, reducedMotion: reducedEffects)
        updateLandmarks(fraction: fraction)
        updateTerrainEffects(at: previousTick, fraction: fraction)
    }

    func advance(deltaTime: TimeInterval, syncing play: DioramaPlay, onTable: Bool) {
        let isPlaying = !play.paused
        if previousRevision != play.revision || previousSection != play.section || playing != isPlaying {
            update(play, onTable: onTable, reducedEffects: reducedEffects)
        }
        advance(deltaTime: deltaTime)
    }

    private var tickFraction: Float {
        guard tickStartedAt > 0 else { return 0 }
        return DioramaTickMotion.fraction(seconds: ProcessInfo.processInfo.systemUptime - tickStartedAt,
                                          ticksPerSecond: ticksPerSecond, speed: tickSpeed)
    }

    private func updateLandmarks(fraction: Float) {
        let tick = Float(previousTick)
        let frame = tick + (playing && !reducedEffects && tickStartedAt > 0 ? fraction : 0)
        for hatch in hatches {
            let beforeOpening = hatch.opening.map { previousTick < $0.lowerBound } ?? false
            hatch.setFrame(beforeOpening ? tick : frame, reducedMotion: reducedEffects)
        }
        let time = frame / Float(ticksPerSecond)
        for hazard in hazards { hazard.draw(time: time, reducedMotion: reducedEffects, contacts:recentWaterContacts, flails:hazardImpacts.flailRipples, rate:Float(ticksPerSecond)) }
        hazardImpacts.draw(frame: frame, rate: Float(ticksPerSecond), reducedMotion: reducedEffects)
        warpEffects.draw(frame: frame, reducedMotion: reducedEffects)
        gadgetEffects.draw(frame: frame, reducedMotion: reducedEffects)
        for (index, rig) in warpRigs {
            if let warp = lastProps[index].warp { rig.draw(warp, fraction: frame - tick, reducedMotion: reducedEffects) }
        }
        for (index, rig) in trapRigs {
            if let trap = lastProps[index].trap { rig.draw(trap, fraction: frame - tick, reducedMotion: reducedEffects) }
        }
        for (index, rig) in buttonRigs {
            if let button = lastProps[index].button { rig.draw(button, fraction: frame - tick, reducedMotion: reducedEffects) }
        }
        for (index, rig) in gateRigs {
            if let gate = lastProps[index].gate { rig.draw(gate, fraction: frame - tick, reducedMotion: reducedEffects) }
        }
        for placement in mechanismRigs {
            if let mechanism = placement.current(in: lastProps) {
                placement.rig.draw(mechanism, tick: previousTick, fraction: frame - tick, reducedMotion: reducedEffects)
            }
        }
        for (index, rig) in utilityRigs {
            if let utility = lastProps[index].utility {
                rig.draw(utility, tick: previousTick, fraction: frame - tick, reducedMotion: reducedEffects)
            }
        }
        for (index, entity) in pickups {
            let offset = Float(lastProps[index].bounds.midX).truncatingRemainder(dividingBy: 24) * 0.21
            let wave = reducedEffects ? 0 : sin(frame * 0.19 + offset)
            entity.orientation = .init(angle: 0.28 * wave, axis: [0, 1, 0])
            entity.scale.y = 1 + 0.08 * wave
        }
    }

    private static func chipLifetime(_ outcome: LemmingTerrainContact.Outcome) -> Float {
        switch outcome {
        case .place: 5
        case .cut: 9
        case .steel: 3
        }
    }

    private func updateTerrainEffects(at tick: Int, fraction: Float) {
        let frame = Float(tick) + (playing ? fraction : 0)
        debris.removeAll { chip in
            let age = frame - Float(chip.tick)
            let lifetime = Self.chipLifetime(chip.outcome)
            guard age >= 0 && age < lifetime else {
                chip.entity.removeFromParent()
                return true
            }
            let t = age / lifetime
            let lift = switch chip.outcome {
            case .place: 2.1 * sin(.pi * t)
            case .cut: 1.8 * t - 10 * t * t
            case .steel: 1.35 * sin(.pi * t)
            }
            chip.entity.position = chip.home + [0, lift, (chip.outcome == .steel ? 1.4 : 3.4) * t]
            chip.entity.scale = SIMD3(1, 0.67, 0.81) * (1 - t) * (chip.outcome == .cut ? 1 : 0.7)
            return false
        }
        for index in dirtThrows.indices.reversed() {
            let clod = dirtThrows[index]
            let phase = (frame - Float(clod.tick)) / (Float(ticksPerSecond) * clod.duration)
            if phase < 0 || phase >= 1 {
                dirtThrows.remove(at: index).entity.removeFromParent()
            } else {
                clod.entity.position = clod.trajectory.position(at: phase)
                clod.entity.orientation = .init(angle: clod.angle * phase, axis: [0, 0, 1])
            }
        }
    }

    private func tossDirt(at foot: SIMD2<Float>, side: Float, tick: Int) {
        let origin = SIMD3<Float>(foot.x + side * 2.38, foot.y + 5.10, 0.28)
        for index in 0..<6 where dirtThrows.count < 72 {
            let spread = Float((index * 37 + tick * 17) % 43) / 43
            let landingX = origin.x + side * (6.8 + 10 * spread)
            let lip = footing?.ledgeHeight(x: landingX, from: foot.y) ?? foot.y - 1
            let trajectory = DioramaDirtThrow(from: origin, side: side, lip: lip, spread: spread)
            let entity = DioramaPuppetTools.clod()
            entity.scale *= index == 0 ? 1.07 : 0.32 + 0.55 * spread
            entity.position = origin
            field.addChild(entity)
            dirtThrows.append(.init(entity: entity, trajectory: trajectory, duration: 0.40 + 0.14 * spread,
                                   angle: side * (3.1 + 6.2 * spread), tick: tick))
        }
    }

    private func addDebris(x: Int, y: Int, tick: Int, outcome: LemmingTerrainContact.Outcome, basalt: Bool = false,
                           name: String = "") {
        let material = outcome == .steel ? steelChipMaterial : basalt ? basaltChipMaterial : debrisMaterial
        let piece = ModelEntity(mesh: debrisMesh, materials: [material])
        let home = SIMD3(Float(x) + 0.5, -Float(y) + 0.5, 3.4)
        piece.name = name
        piece.position = home
        piece.scale = [1, 0.67, 0.81]
        piece.components.set(DynamicLightShadowComponent(castsShadow: false))
        field.addChild(piece)
        debris.append(.init(entity: piece, home: home, tick: tick, outcome: outcome))
    }

    func levelPoint(_ point: SIMD3<Float>) -> MobilePoint? {
        guard let section = visibleSection else { return nil }
        return .init(x: Double(point.x) + Double(section.x), y: Double(section.y) - Double(point.y))
    }

    private static func material(at index: Int, solid: UInt8, frozen: Bool, in map: MobileDioramaTerrain,
                                 rigidTribesSteel: Bool = false, tribesTileMaterial: DioramaMaterial? = nil) -> DioramaMaterial {
        guard solid != 0 else { return .earth }
        let isSteel = map.steel.indices.contains(index) && map.steel[index] != 0
        if frozen, !isSteel { return .ice }
        if !isSteel, let owners = map.stonerOwners, owners.indices.contains(index), owners[index] != 0 { return .petrified }
        if map.initialSolid.indices.contains(index), map.initialSolid[index] == 0 { return .construction }
        let offset = index * 4
        guard map.artwork.indices.contains(offset + 3), map.artwork[offset + 3] > 0 else { return isSteel ? .steel : .earth }
        if isSteel, rigidTribesSteel { return .steelArtwork }
        if !isSteel, let tribesTileMaterial { return tribesTileMaterial }
        let r = Int(map.artwork[offset]), g = Int(map.artwork[offset + 1]), b = Int(map.artwork[offset + 2])
        if isSteel, max(r, g, b) - min(r, g, b) < 36 {
            return .steel
        }
        if !isSteel, map.spatialTerrainDetails.indices.contains(index) {
            switch NxlvSpatialTerrainDetail(rawValue: map.spatialTerrainDetails[index]) {
            case .root: return .rootArtwork
            case .log: return .logArtwork
            case .logLashing: return .logLashing
            case .bone: return .boneArtwork
            case .sign: return .signArtwork
            case .cross: return .crossArtwork
            case .wellRoof: return .wellRoof
            case .wellPost: return .wellPost
            case .wellBody: return .wellBody
            case .marker: return .markerArtwork
            default: break
            }
        }
        switch map.style {
        case 0: return g > r + 5 && g > b * 6 / 5 ? .turf : .earth
        case 1: return r > 125 && r > g * 3 / 2 ? .ember : .charcoal
        case 2: return .marble
        case 3: return .plaster
        case 4: return .crystal
        default:
            switch map.authoredSurface {
            case .unspecified: return .artwork
            case .bedrock: return .artworkRock
            case .masonry: return .masonry
            }
        }
    }

    private static func makeSourceMaterial(_ map: MobileDioramaTerrain,
                                           section: DioramaSection, smoothDetail: Bool = false, sectionRGBA: [UInt8]? = nil) -> PhysicallyBasedMaterial {
        var surface = makeTerrainMaterial(.artwork)
        guard map.artwork.count == map.width * map.height * 4 else { return surface }
        let useMaterialFacade = sectionRGBA?.count == section.width * section.height * 16
        let scale = useMaterialFacade || map.highResolutionArtwork.count == map.width * map.height * 16 ? 2 : 1
        let source = scale == 2 ? map.highResolutionArtwork : map.artwork
        let width = section.width * scale, height = section.height * scale
        var rgba: [UInt8] = []
        if useMaterialFacade, let sectionRGBA { rgba = sectionRGBA }
        else {
            rgba.reserveCapacity(width * height * 4)
            let rowBytes = width * 4
            for row in 0..<height {
                let start = ((section.y * scale + row) * (map.width * scale) + section.x * scale) * 4
                rgba.append(contentsOf: source[start..<(start + rowBytes)])
            }
        }
        if let image = makeImage(rgba, width: width, height: height, interpolates: false),
           let texture = try? TextureResource(image: image, options: .init(semantic: .color)) {
            surface.baseColor = .init(texture: .init(texture, sampler: smoothDetail ? smoothDetailSampler : authoredTerrainSampler))
            // Fine relief follows the same authentic Macintosh pixels. This is
            // a bounded normal-map detail, not permission to reshape a carved block.
            if useMaterialFacade, let relief = facadeReliefNormal(rgba, width: width, height: height) {
                surface.normal = .init(texture: .init(relief, sampler: smoothDetailSampler))
            }
        }
        return surface
    }

    private static func facadeReliefNormal(_ rgba: [UInt8], width: Int, height: Int) -> TextureResource? {
        guard width > 0, height > 0, rgba.count == width * height * 4 else { return nil }
        let light: [Float] = (0..<(width * height)).map { i in
            let p = i * 4
            return (0.2126 * Float(rgba[p]) + 0.7152 * Float(rgba[p+1]) + 0.0722 * Float(rgba[p+2])) / 255
        }
        func sample(_ x: Int, _ y: Int, _ centre: Float) -> Float {
            let index = min(height - 1,max(0,y)) * width + min(width - 1,max(0,x))
            return rgba[index * 4 + 3] > 0 ? light[index] : centre
        }
        func byte(_ value: Float) -> UInt8 { UInt8(clamping: Int((value * 0.5 + 0.5) * 255)) }
        var normals = [UInt8](repeating: 255, count: rgba.count)
        for y in 0..<height { for x in 0..<width {
            let i = y * width + x, p = i * 4
            let c = light[i]
            let dx = sample(x-1,y,c) - sample(x+1,y,c)
            let dy = sample(x,y+1,c) - sample(x,y-1,c)
            let n = simd_normalize(SIMD3<Float>(dx * 0.55, dy * 0.55, 1))
            normals[p] = byte(n.x); normals[p+1] = byte(n.y); normals[p+2] = byte(n.z)
        }}
        guard let image = makeImage(normals, width: width, height: height) else { return nil }
        return try? TextureResource(image: image, options: .init(semantic: .normal))
    }

    private static let smoothDetailSampler: MaterialParameters.Texture.Sampler = {
        let sampler = MTLSamplerDescriptor()
        sampler.sAddressMode = .clampToEdge
        sampler.tAddressMode = .clampToEdge
        sampler.magFilter = .linear
        sampler.minFilter = .linear
        sampler.mipFilter = .linear
        sampler.maxAnisotropy = 8
        return .init(sampler)
    }()

    /// Flat terrain uses the renderer's 2× authored layer when available,
    /// not a scaled copy of the 1× collision raster. Mipmaps preserve legibility
    /// at a distance, with anisotropic sampling at oblique tabletop angles.
    private static let authoredTerrainSampler: MaterialParameters.Texture.Sampler = {
        let sampler = MTLSamplerDescriptor()
        sampler.sAddressMode = .clampToEdge
        sampler.tAddressMode = .clampToEdge
        sampler.magFilter = .nearest
        sampler.minFilter = .linear
        sampler.mipFilter = .linear
        sampler.maxAnisotropy = 8
        return .init(sampler)
    }()

    private static let depthTerrainSampler: MaterialParameters.Texture.Sampler = {
        let sampler = MTLSamplerDescriptor()
        sampler.sAddressMode = .repeat
        sampler.tAddressMode = .repeat
        sampler.magFilter = .linear
        sampler.minFilter = .linear
        sampler.mipFilter = .linear
        sampler.maxAnisotropy = 8
        return .init(sampler)
    }()

    /// Reuse the bundled, native-size sandstone relief rather than enlarging
    /// a 128px generated tile. The neutral albedo transfers grain without
    /// painting its brown cast over the source style.
    private static let sandstoneGrain: MaterialParameters.Texture? = {
        let url = DioramaCraft.assetDirectory.appendingPathComponent("Sandstone.jpg")
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let width = image.width, height = image.height
        guard width > 0, height > 0, width <= 2048, height <= 2048 else { return nil }
        var intensities = [UInt8](repeating: 0, count: width * height)
        let decoded = intensities.withUnsafeMutableBytes { pixels in
            guard let context = CGContext(data: pixels.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard decoded else { return nil }
        let mean = intensities.reduce(0) { $0 + Int($1) } / intensities.count
        var rgba = [UInt8](repeating: 255, count: intensities.count * 4)
        for (index, value) in intensities.enumerated() {
            let light = UInt8(clamping: 222 + (Int(value) - mean) * 3 / 2)
            let offset = index * 4
            rgba[offset] = light
            rgba[offset + 1] = light
            rgba[offset + 2] = light
        }
        guard let neutral = makeImage(rgba, width: width, height: height),
              let texture = try? TextureResource(image: neutral, options: .init(semantic: .color)) else { return nil }
        return .init(texture, sampler: depthTerrainSampler)
    }()

    private static let sandstoneNormal =
        DioramaCraft.surfaceTexture("SandstoneNormal", extension: "png", semantic: .normal)

    private struct RepeatingMacPatch {
        let material: PhysicallyBasedMaterial
        let width: Float
        let height: Float
    }

    private struct TerrainFinish: Hashable {
        let material: DioramaMaterial
        let freshBasalt: Bool
        let artworkFront: Bool
        let flutedShaft: Bool
        let macKind: DioramaMacTribesFacade.Kind?
    }

    /// Continue this section's colour into the depth, without sampling
    /// transparent or decorative pixels outside actual terrain.
    private static func artworkStone(_ map: MobileDioramaTerrain, section: DioramaSection) -> PhysicallyBasedMaterial {
        guard map.artwork.count == map.width * map.height * 4 else {
            return makeTerrainMaterial(.artwork, sculptedArtwork: true)
        }
        var sum = SIMD3<Int>(repeating: 0), weight = 0
        func solidAt(_ x: Int, _ y: Int) -> Bool {
            (0..<map.width).contains(x) && (0..<map.height).contains(y)
                && map.initialSolid[y * map.width + x] != 0
        }
        for y in section.y..<(section.y + section.height) {
            for x in section.x..<(section.x + section.width) where solidAt(x, y) {
                let i = y * map.width + x
                let offset = i * 4
                guard map.artwork[offset + 3] >= 192,
                      material(at: i, solid: map.initialSolid[i], frozen: false, in: map).usesTerrainArtwork else { continue }
                let colour = SIMD3(Int(map.artwork[offset]), Int(map.artwork[offset + 1]), Int(map.artwork[offset + 2]))
                let interior = solidAt(x - 1, y) && solidAt(x + 1, y) && solidAt(x, y - 1) && solidAt(x, y + 1)
                // The source outline may be very dark. Include the opaque
                // interior palette instead of treating that outline as fill.
                let sampleWeight = interior ? 3 : 2
                sum = sum &+ (colour &* sampleWeight)
                weight += sampleWeight
            }
        }
        let colour = weight > 0
            ? (UInt8(sum.x / weight), UInt8(sum.y / weight), UInt8(sum.z / weight)) : nil
        return makeTerrainMaterial(.artwork, sculptedArtwork: true, artworkColour: colour)
    }

    // Native-size diorama material, independent of the original 16×8 L2 artwork;
    // shallow channels on shafts are geometry, not projected palette stripes.
    private static let workedSandstone: PhysicallyBasedMaterial = {
        var surface = makeTerrainMaterial(.artwork, sculptedArtwork: true, artworkColour: (170, 137, 104))
        surface.roughness = 0.86
        return surface
    }()

    private static let tribesOchreShaft: PhysicallyBasedMaterial = {
        // Classic-style L2 tile 159 uses (210,178,64) for broad light faces and
        // (178,129,32) for mid-tones. Tint the neutral grain between them and
        // leave ridge shading to the matte material under the same room lights.
        var surface = makeTerrainMaterial(.artwork, sculptedArtwork: true, artworkColour: (210, 155, 46))
        surface.roughness = 0.89
        return surface
    }()

    private static let cutBasalt: PhysicallyBasedMaterial = {
        var surface = DioramaCraft.stone
        surface.baseColor.tint = UIColor(red: 0.75, green: 0.64, blue: 0.56, alpha: 1)
        return surface
    }()

    private static func makeTerrainMesh(_ chunk: DioramaChunk,
                                        materials: [DioramaMaterial: PhysicallyBasedMaterial],
                                        artworkSide: PhysicallyBasedMaterial?, width: Int, height: Int,
                                        macPatches: [DioramaMacTribesFacade.Kind: RepeatingMacPatch] = [:],
                                        tribesTiles: [UInt16] = [], tribesColumns: Int = 0,
                                        originX: Int = 0, originY: Int = 0) -> Entity {
        let entity = Entity()
        func materialKind(_ face: DioramaFace, fluted: Bool, front: Bool) -> DioramaMacTribesFacade.Kind? {
            guard !macPatches.isEmpty, !front, tribesColumns > 0 else { return nil }
            // The original shaft sprite bakes directional highlight stripes into flat art.
            // For an actual fluted volume use the matching Macintosh gold stone grain,
            // and allow the real curved ridges to create their own light and shadow.
            if fluted { return macPatches[.ashlar] != nil ? .ashlar : .shaft }
            if face.material == .steelArtwork || face.material == .steel { return .steel }
            guard face.material.usesTerrainArtwork else { return nil }
            let centre = (face.a + face.b + face.c + face.d) / 4
            let x = Int(floor(centre.x)) + originX
            let y = Int(floor(centre.y)) + originY
            for (dx,dy) in [(0,0), (-1,0), (0,-1), (-1,-1), (1,0), (0,1)] {
                let px = x + dx, py = y + dy
                guard px >= 0, py >= 0, px / 16 < tribesColumns else { continue }
                let index = (py / 8) * tribesColumns + px / 16
                if tribesTiles.indices.contains(index), let kind = DioramaMacTribesFacade.kind(tile: tribesTiles[index]), macPatches[kind] != nil { return kind }
            }
            return nil
        }
        let parts = Dictionary(grouping: chunk.faces) {
            let sourceProfiled = $0.shaft?.isSourceProfiled == true
            let fluted = ($0.shaft?.flutes ?? 0) > 0
            // Front art is projection-registered to the same 2D source samples that
            // generate the relief. A circumference wrap belongs only on hidden sides/rear.
            let front = (!fluted || sourceProfiled) && $0.material.usesTerrainArtwork && $0.surface == .front
            let wrapColumn = (fluted || sourceProfiled) && !front
            return TerrainFinish(material: $0.material,
                          freshBasalt: $0.freshCut && ($0.material == .ember || $0.material == .charcoal),
                          artworkFront: front, flutedShaft: wrapColumn,
                          macKind: materialKind($0, fluted: wrapColumn, front: front))
        }
        for (finish, faces) in parts {
            let material = finish.material
            var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = []
            var uv: [SIMD2<Float>] = [], triangles: [UInt32] = []
            positions.reserveCapacity(faces.count * 4)
            normals.reserveCapacity(faces.count * 4)
            uv.reserveCapacity(faces.count * 4)
            triangles.reserveCapacity(faces.count * 6)
            for face in faces {
                let source = [face.a, face.b, face.c, face.d]
                let points = source.map { SIMD3($0.x, -$0.y, $0.z) }
                // One triangle can collapse where a circular shaft closes at the shoulder.
                let first = simd_cross(points[2] - points[0], points[1] - points[0])
                let second = simd_cross(points[3] - points[0], points[2] - points[0])
                let cross = simd_length_squared(first) > 0.000001 ? first : second
                let normal = simd_length_squared(cross) > 0.000001 ? simd_normalize(cross) : SIMD3(0, 0, 1)
                let base = UInt32(positions.count)
                positions += points
                normals += source.map { point in
                    guard let smooth = chunk.normals[point] else { return normal }
                    return SIMD3(smooth.x, -smooth.y, smooth.z)
                }
                if finish.flutedShaft, let shaft = face.shaft {
                    if let kind = finish.macKind, let patch = macPatches[kind] {
                        // Integral repeats avoid interpolating through a seam in the circular shaft.
                        let turns = max(1, (2 * Float.pi * shaft.radius / max(1, patch.width)).rounded())
                        uv += zip(shaft.wrappedFace(source), source).map { coord, point in
                            [coord.x * turns, -point.y / max(1, patch.height)]
                        }
                    } else { uv += shaft.wrappedFace(source) }
                } else if let kind = finish.macKind, let patch = macPatches[kind] {
                    // Use the real Mac material's native density on every planar exposure.
                    uv += source.map {
                        if abs(normal.x) > max(abs(normal.y), abs(normal.z)) { return [-$0.z / max(1, patch.width), -$0.y / max(1, patch.height)] }
                        if abs(normal.y) > abs(normal.z) { return [$0.x / max(1, patch.width), -$0.z / max(1, patch.height)] }
                        return [$0.x / max(1, patch.width), -$0.y / max(1, patch.height)]
                    }
                } else {
                    uv += source.map {
                        if !finish.artworkFront, let shaft = face.shaft { return shaft.wrapCoordinate(at: $0) }
                        if material == .masonry && !finish.artworkFront {
                            // Project each straight exposure in its own plane, never skew brick joints
                            // through the diagonal depth transform used by natural rock.
                            if abs(normal.x) > max(abs(normal.y), abs(normal.z)) { return [-$0.z / 32, -$0.y / 32] }
                            if abs(normal.y) > abs(normal.z) { return [$0.x / 32, -$0.z / 32] }
                            return [$0.x / 32, -$0.y / 32]
                        }
                        return DioramaTerrainUV.coordinate(at: $0, material: material, authoredFront: finish.artworkFront,
                                                           width: width, height: height)
                    }
                }
                triangles += [base, base + 2, base + 1, base, base + 3, base + 2]
            }
            var descriptor = MeshDescriptor()
            descriptor.positions = .init(positions)
            descriptor.normals = .init(normals)
            descriptor.textureCoordinates = .init(uv)
            descriptor.primitives = .triangles(triangles)
            let finishMaterial: PhysicallyBasedMaterial?
            if finish.freshBasalt { finishMaterial = cutBasalt }
            else if let kind = finish.macKind, let patch = macPatches[kind] { finishMaterial = patch.material }
            else if !finish.artworkFront && material.isAuthoredDetail { finishMaterial = detailSide(material) }
            else if material == .steelArtwork && !finish.artworkFront { finishMaterial = materials[.steel] }
            else if finish.flutedShaft { finishMaterial = tribesOchreShaft }
            else if material == .masonry && !finish.artworkFront { finishMaterial = workedSandstone }
            else if material.usesTerrainArtwork && !finish.artworkFront { finishMaterial = artworkSide ?? materials[material] }
            else { finishMaterial = materials[material] }
            guard let mesh = try? MeshResource.generate(from: [descriptor]),
                  let surface = finishMaterial else { continue }
            entity.addChild(ModelEntity(mesh: mesh, materials: [surface]))
        }
        return entity
    }

    private static func detailSide(_ material: DioramaMaterial) -> PhysicallyBasedMaterial {
        switch material {
        case .rootArtwork: DioramaCraft.root
        case .logArtwork: logBark
        case .logLashing: DioramaCraft.slate
        case .boneArtwork: boneDetailSide
        case .signArtwork, .wellPost: DioramaCraft.wood
        case .wellRoof: clayTileSide
        case .wellBody, .markerArtwork, .crossArtwork: carvedStoneSide
        default: DioramaCraft.stone
        }
    }

    private static let logBark: PhysicallyBasedMaterial = {
        let size = 96
        var bytes: [UInt8] = []
        bytes.reserveCapacity(size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                let u = Float(x) / Float(size), v = Float(y) / Float(size)
                let bend = sin(v * 2 * .pi + u * 5) * 0.11
                let grain = sin((u * 15 + bend) * 2 * .pi) * 0.5 + sin((u * 31 + bend * 0.7) * 2 * .pi) * 0.26
                let crack = pow(max(0, sin((u * 9 + bend) * 2 * .pi)), 12)
                let noise = Float((x * 71 + y * 47 + x * y * 11) % 19 - 9)
                let light = 16 * grain - 18 * crack + noise * 0.85
                bytes += [UInt8(clamping: Int(104 + light)), UInt8(clamping: Int(66 + light * 0.83)),
                          UInt8(clamping: Int(37 + light * 0.61)), 255]
            }
        }
        var surface = DioramaCraft.wood
        if let image = makeImage(bytes, width: size, height: size),
           let texture = try? TextureResource(image: image, options: .init(semantic: .color)) {
            surface.baseColor = .init(texture: .init(texture, sampler: depthTerrainSampler))
        }
        return surface
    }()

    private static let clayTileSide = DioramaCraft.finish(
        UIColor(red: 0.45, green: 0.23, blue: 0.13, alpha: 1), roughness: 0.83)
    private static let carvedStoneSide = DioramaCraft.finish(
        UIColor(red: 0.36, green: 0.36, blue: 0.40, alpha: 1), roughness: 0.93)
    private static let boneDetailSide = DioramaCraft.finish(
        UIColor(red: 0.64, green: 0.51, blue: 0.36, alpha: 1), roughness: 0.85)

    private static func makeTerrainMaterial(_ type: DioramaMaterial, sculptedArtwork: Bool = false,
                                            artworkColour: (UInt8, UInt8, UInt8)? = nil) -> PhysicallyBasedMaterial {
        switch type {
        case .earth: return DioramaCraft.clay
        case .turf: return DioramaCraft.turf
        case .stone: return DioramaCraft.stone
        case .strata:
            return DioramaCraft.ochre
        default: break
        }
        let color: (UInt8, UInt8, UInt8)
        switch type {
        case .earth: color = (162, 78, 49)
        case .strata: color = (195, 124, 66)
        case .turf: color = (104, 118, 46)
        case .stone: color = (126, 119, 105)
        case .steel, .steelArtwork: color = (94, 121, 147)
        case .construction: color = (211, 139, 63)
        case .charcoal: color = (61, 35, 45)
        case .ember: color = (174, 52, 34)
        case .marble: color = (180, 143, 164)
        case .plaster: color = (196, 147, 84)
        case .crystal: color = (70, 128, 184)
        case .artwork, .artworkRock, .masonry, .rootArtwork, .boneArtwork, .signArtwork, .crossArtwork,
             .wellRoof, .wellPost, .wellBody, .markerArtwork, .logArtwork, .logLashing: color = artworkColour ?? (128, 94, 72)
        case .ice: color = (127, 192, 208)
        case .petrified: color = (115, 137, 140)
        }
        var material = PhysicallyBasedMaterial()
        material.roughness = .init(floatLiteral: type == .ice ? 0.27 : type == .steel || type == .crystal ? 0.42 : 0.93)
        material.metallic = .init(floatLiteral: type == .steel ? 0.55 : 0)
        material.baseColor = .init(tint: UIColor(red: CGFloat(color.0) / 255,
                                                green: CGFloat(color.1) / 255, blue: CGFloat(color.2) / 255, alpha: 1))
        if type == .artwork, sculptedArtwork, let grain = sandstoneGrain {
            material.baseColor.texture = grain
            if let sandstoneNormal { material.normal = .init(texture: sandstoneNormal) }
        } else {
            if let texture = try? grain(type, color: color) {
                material.baseColor = .init(texture: .init(texture, sampler: depthTerrainSampler))
            }
            if (type != .artwork || sculptedArtwork), let normal = try? surfaceNormal(type) {
                material.normal = .init(texture: .init(normal, sampler: depthTerrainSampler))
            }
        }
        return material
    }

    private static func grain(_ type: DioramaMaterial, color: (UInt8, UInt8, UInt8)) throws -> TextureResource {
        let size = 128
        var bytes: [UInt8] = []
        bytes.reserveCapacity(size * size * 4)
        var state: UInt64 = 8_391 + UInt64(type.rawValue) * 13
        func channel(_ value: UInt8, delta: Int) -> UInt8 { UInt8(clamping: Int(value) + delta) }
        for y in 0..<size {
            for x in 0..<size {
                state = state &* 2_862_933_555_777_941_757 &+ 3_037_000_493
                let noise = Int((state >> 33) & 31) - 16
                let wave = sin(Float(y) * 0.25 + sin(Float(x) * 0.19))
                let fibres = type == .turf ? Int(9 * sin(Float(x) * 2.2 + wave)) : 0
                let pattern = Int(8 * wave + 5 * sin(Float(x + y) * 0.12))
                let delta = noise + pattern + fibres
                bytes += [channel(color.0, delta: delta), channel(color.1, delta: delta),
                          channel(color.2, delta: delta), 255]
            }
        }
        guard let image = makeImage(bytes, width: size, height: size) else { throw CocoaError(.coderInvalidValue) }
        return try TextureResource(image: image, options: .init(semantic: .color))
    }

    private static func surfaceNormal(_ type: DioramaMaterial) throws -> TextureResource {
        let size = 64
        let twoPi = Float.pi * 2
        let relief: Float = type == .turf || type == .earth || type == .strata ? 0.86 : 0.24
        func surface(_ x: Int, _ y: Int) -> Float {
            let u = Float(x) * twoPi / Float(size), v = Float(y) * twoPi / Float(size)
            let broad = sin(u * 3 + cos(v * 2)) * cos(v * 3 - sin(u))
            let grit = sin(u * 13 + v * 9) * cos(u * 7 - v * 11)
            return broad * 0.46 + grit * 0.13 + (type == .turf ? sin(u * 21 + cos(v * 2)) * 0.17 : 0)
        }
        func encode(_ value: Float) -> UInt8 { UInt8(clamping: Int((value * 0.5 + 0.5) * 255)) }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                let du = (surface(x - 1, y) - surface(x + 1, y)) * relief
                let dv = (surface(x, y - 1) - surface(x, y + 1)) * relief
                let normal = simd_normalize(SIMD3(du, dv, 1))
                bytes += [encode(normal.x), encode(normal.y), encode(normal.z), 255]
            }
        }
        guard let image = makeImage(bytes, width: size, height: size) else { throw CocoaError(.coderInvalidValue) }
        return try TextureResource(image: image, options: .init(semantic: .normal))
    }

    private static func makeImage(_ bytes: [UInt8], width: Int, height: Int, interpolates: Bool = true) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let color = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: color,
                       bitmapInfo: .init(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: interpolates, intent: .defaultIntent)
    }

    static func box(_ size: SIMD3<Float>, color: UIColor, radius: Float = 0) -> ModelEntity {
        ModelEntity(mesh: .generateBox(size: size, cornerRadius: radius),
                    materials: [SimpleMaterial(color: color, roughness: 0.9, isMetallic: false)])
    }

    private static func prop(_ marker: MobileDioramaProp, x: Int, y: Int) -> (root: Entity, pickup: Entity?) {
        let parent = Entity()
        var pickup: Entity?
        let rect = marker.bounds
        let w = max(2, Float(rect.width)), h = max(2, Float(rect.height))
        parent.position = [Float(rect.x) + w / 2 - Float(x), -Float(rect.y) - h + Float(y), 0.75]
        switch marker.kind {
        case .hatch, .exit, .fire, .water, .teleporter, .trap, .button, .mechanism, .utility: break
        case .pickup:
            let block = box([w, h, 7], color: .systemYellow, radius: 0.6)
            block.position.y = h / 2
            parent.addChild(block)
            pickup = block
        case .oneWayLeft, .oneWayRight:
            let shaft = box([w * 0.5, 1, 1.4], color: .systemYellow, radius: 0.15)
            let head = box([2, 2, 1.4], color: .systemYellow, radius: 0.15)
            head.orientation = .init(angle: .pi / 4, axis: [0, 0, 1])
            shaft.position.y = h / 2
            head.position = [marker.kind == .oneWayLeft ? -w / 4 : w / 4, h / 2, 0]
            parent.addChild(shaft)
            parent.addChild(head)
        }
        return (parent, pickup)
    }
}
