import LemmingsDiorama
import LemmingsMobileCore
import RealityKit
import simd
import UIKit

@MainActor
final class DioramaScene {
    let root = Entity()
    let field = Entity()
    private let stage = Entity()
    private var terrain = DioramaTerrain()
    private var chunks: [DioramaChunkID: Entity] = [:]
    private var actors: [Int: DioramaFigure] = [:]
    private var base: ModelEntity?
    private var baseBottom: Float = -77
    private var plinthTopInField: Float = -145
    private var run: UUID?
    private var previousSolid: [UInt8] = []
    private var previousRevision = -1
    private var previousTick = 0
    private var playing = false
    private var reducedEffects = false
    private var footing: DioramaFooting?
    private let sound = DioramaSound()

    private struct Crumb {
        let entity: ModelEntity
        let origin: SIMD3<Float>
        let velocity: SIMD3<Float>
        let tick: Int
    }

    private var crumbs: [Crumb] = []
    private let crumbMesh: MeshResource = {
        var mesh = DioramaCraftMesh()
        mesh.loft([(0, 0.15, 0.15, 0.18), (0.20, -0.10, 0.57, 0.46),
                   (0.46, 0.05, 0.40, 0.32), (0.62, 0.18, 0.10, 0.14)], sides: 6)
        return mesh.resource() ?? .generateSphere(radius: 0.45)
    }()
    private let terrainMaterials: [DioramaMaterial: PhysicallyBasedMaterial] = [
        .earth: DioramaCraft.clay,
        .turf: DioramaCraft.turf,
        .stone: DioramaCraft.stone,
        .strata: DioramaCraft.strata,
        .steel: DioramaCraft.finish(UIColor(red: 0.36, green: 0.37, blue: 0.36, alpha: 1), roughness: 0.63, metal: 0.36),
        .construction: DioramaCraft.finish(UIColor(red: 0.63, green: 0.39, blue: 0.21, alpha: 1), roughness: 0.91)
    ]

    init() {
        root.addChild(stage)
        stage.addChild(field)
        installLighting()
    }

    private func installLighting() {
        let key = DirectionalLight()
        key.name = "Window Key"
        key.light.color = UIColor(red: 1, green: 0.86, blue: 0.71, alpha: 1)
        key.light.intensity = 4300
        key.shadow = .init(shadowProjection: .automatic(maximumDistance: 1.35), depthBias: 0.78)
        key.look(at: [0.08, -0.05, 0], from: [-0.58, 0.52, 0.55], relativeTo: nil)
        root.addChild(key)

        let fill = DirectionalLight()
        fill.name = "Room Fill"
        fill.light.color = UIColor(red: 0.85, green: 0.91, blue: 1, alpha: 1)
        fill.light.intensity = 1700
        fill.look(at: [0, 0, 0], from: [0.42, 0.14, 0.60], relativeTo: nil)
        root.addChild(fill)

        let rim = DirectionalLight()
        rim.name = "Wool Rim"
        rim.light.color = UIColor(red: 1, green: 0.94, blue: 0.77, alpha: 1)
        rim.light.intensity = 730
        rim.look(at: [0, 0, 0], from: [0.10, 0.60, -0.48], relativeTo: nil)
        root.addChild(rim)
    }

    func update(_ play: DioramaPlay, onTable: Bool, reducedEffects: Bool) {
        stage.scale = .init(repeating: 0.00225 * play.scale)
        stage.orientation = .init(angle: play.yaw, axis: [0, 1, 0])
        stage.position.y = onTable ? -baseBottom * stage.scale.y : -0.105
        let isPlaying = !play.paused
        guard run != play.runID || previousRevision != play.revision || playing != isPlaying
            || self.reducedEffects != reducedEffects else { return }
        guard let session = play.session, let map = session.dioramaTerrain else { return }
        let wasPlaying = playing
        playing = isPlaying
        self.reducedEffects = reducedEffects
        let freshScene = run != play.runID
        let section = DioramaSection(width: map.width, height: map.height, index: 0)
        let tick = session.snapshot.tick
        if freshScene { rebuildStage(section: section, map: map, props: session.dioramaProps) }
        if onTable { stage.position.y = -baseBottom * stage.scale.y }

        let hasNewTick = !freshScene && tick > previousTick && previousRevision != play.revision
        let playSounds = hasNewTick && (playing || wasPlaying && session.isSimulationComplete)
            && play.sound && play.tabletop == onTable
        if map.solid != previousSolid {
            let newCut = updateTerrain(map, section: section, tick: tick, showCrumbs: hasNewTick && playing && !reducedEffects)
            if playSounds, let newCut { sound.playCut(in: field, at: newCut) }
            previousSolid = map.solid
        }
        updateCrumbs(tick: tick, reducedEffects: reducedEffects || tick < previousTick)
        updateActors(session, play: play, section: section, tick: tick, reducedEffects: reducedEffects)
        if playSounds || (!freshScene && previousRevision != play.revision && play.lastAssignmentTick == tick
                          && play.sound && play.tabletop == onTable) {
            sound.play(play.soundCues, in: field, left: section.x, top: section.y)
        }
        run = play.runID
        previousRevision = play.revision
        previousTick = tick
    }

    private func rebuildStage(section: DioramaSection, map: MobileDioramaTerrain, props: [MobileDioramaProp]) {
        terrain = DioramaTerrain()
        previousSolid = []
        field.children.removeAll()
        chunks.removeAll()
        actors.removeAll()
        crumbs.removeAll()
        base?.removeFromParent()
        field.position = [-Float(section.width) / 2, Float(section.height) / 2, 0]

        let depth: Float = 66
        let thickness: Float = 5.4
        let floor = Self.mouldingRow(in: map, section: section)
        plinthTopInField = -Float(floor)
        let surface = Float(section.height) / 2 + plinthTopInField
        baseBottom = surface - thickness
        let moulding = DioramaCraft.finish(UIColor(red: 0.115, green: 0.081, blue: 0.064, alpha: 1), roughness: 0.82)
        let newBase = DioramaCraft.box([Float(section.width) + 10, thickness, depth], moulding, radius: 1.65)
        newBase.name = "Tabletop plinth"
        newBase.position = [0, surface - thickness / 2, -18.5]
        newBase.components.set(GroundingShadowComponent(castsShadow: true, receivesShadow: true))
        stage.addChild(newBase)
        base = newBase

        for marker in props {
            if let entity = Self.landmark(marker, section: section) { field.addChild(entity) }
        }
    }

    private static func mouldingRow(in map: MobileDioramaTerrain, section: DioramaSection) -> Int {
        let bottom = section.y + section.height - 1
        let first = section.x + section.width / 4
        let last = section.x + section.width * 3 / 4
        let samples = stride(from: first, through: last, by: 8).compactMap { x in
            stride(from: bottom, through: section.y + section.height * 3 / 4, by: -1)
                .first { y in map.initialSolid[y * map.width + x] != 0 }
        }.sorted()
        let row = samples.isEmpty ? bottom : samples[samples.count / 2] - 4
        return row - section.y
    }

    private func updateTerrain(_ map: MobileDioramaTerrain, section: DioramaSection, tick: Int,
                               showCrumbs: Bool) -> SIMD3<Float>? {
        var solid: [UInt8] = []
        var materials: [DioramaMaterial] = []
        var cut: SIMD3<Float>?
        solid.reserveCapacity(section.width * section.height)
        materials.reserveCapacity(section.width * section.height)
        for y in section.y..<(section.y + section.height) {
            for x in section.x..<(section.x + section.width) {
                let i = y * map.width + x
                let cell = map.solid[i]
                if cell == 0, previousSolid.indices.contains(i), previousSolid[i] != 0 {
                    let point = SIMD3(Float(x - section.x) + 0.5, Float(section.y - y) + 0.5, 0.4)
                    cut = cut ?? point
                    if showCrumbs, crumbs.count < 23, (x + y * 3) % 5 == 0 {
                        addCrumb(at: point, tick: tick, phase: x * 131 + y * 47)
                    }
                }
                solid.append(cell)
                materials.append(Self.material(at: i, solid: cell, in: map))
            }
        }
        footing = DioramaFooting(width: section.width, height: section.height, solid: solid)
        let changes = terrain.update(width: section.width, height: section.height, solid: solid, material: materials)
        for (id, chunk) in changes {
            chunks.removeValue(forKey: id)?.removeFromParent()
            guard !chunk.faces.isEmpty else { continue }
            let entity = makeTerrainMesh(chunk)
            DioramaTerrainDetails.add(to: entity, chunk: chunk, section: section, map: map, visibleSolid: solid)
            field.addChild(entity)
            chunks[id] = entity
        }
        return cut
    }

    private func updateActors(_ session: any MobileGameSession, play: DioramaPlay,
                              section: DioramaSection, tick: Int, reducedEffects: Bool) {
        let visible = session.dioramaActors.filter {
            $0.foot.x >= Double(section.x) && $0.foot.x < Double(section.x + section.width)
                && $0.foot.y >= Double(section.y - 32) && $0.foot.y < Double(section.y + section.height + 18)
        }
        let visibleIDs = Set(visible.map(\.id))
        for id in actors.keys.filter({ !visibleIDs.contains($0) }) {
            actors.removeValue(forKey: id)?.root.removeFromParent()
        }
        let assignment = Dictionary(uniqueKeysWithValues: play.candidates.map { ($0.id, $0.assignment) })
        let contacts = reducedEffects ? [:] : DioramaPuppetCompany.contacts(for: visible.map {
            let action = $0.action.lowercased()
            return DioramaPuppetCompany.Member(id: $0.id,
                point: [Float($0.foot.x - Double(section.x)), Float(Double(section.y) - $0.foot.y)],
                available: action == "walking" || action == "blocking")
        }, footing: footing)
        for actor in visible {
            let figure: DioramaFigure
            if let existing = actors[actor.id] { figure = existing }
            else {
                figure = DioramaFigure(id: actor.id)
                field.addChild(figure.root)
                actors[actor.id] = figure
            }
            figure.update(actor, x: section.x, y: section.y, tick: tick, interval: Float(1 / session.ticksPerSecond),
                playing: playing, footing: footing, state: assignment[actor.id],
                focused: play.selectedActor == actor.id, confirmed: play.lastAssignment == actor.id
                    && play.lastAssignmentTick.map { tick >= $0 && tick - $0 < 3 } == true,
                reducedEffects: reducedEffects, contact: contacts[actor.id], detailed: true,
                simulateCloth: !reducedEffects)
        }
    }

    func advance(deltaTime: TimeInterval) {
        guard playing else { return }
        let elapsed = Float(min(0.05, max(0, deltaTime)))
        for figure in actors.values { figure.advance(elapsed) }
    }

    private func addCrumb(at point: SIMD3<Float>, tick: Int, phase: Int) {
        let piece = ModelEntity(mesh: crumbMesh, materials: [phase.isMultiple(of: 3) ? DioramaCraft.strata : DioramaCraft.clay])
        piece.position = point
        let spread = Float(phase % 13) / 12 - 0.5
        piece.scale = .init(repeating: 0.65 + Float(phase % 9) * 0.105)
        field.addChild(piece)
        crumbs.append(.init(entity: piece, origin: point,
                            velocity: [spread * 0.71, 0.51 - abs(spread) * 0.46, 0.27 + abs(spread) * 1.04], tick: tick))
    }

    private func updateCrumbs(tick: Int, reducedEffects: Bool) {
        crumbs.removeAll { crumb in
            let age = tick - crumb.tick
            if age < 0 || age > 12 || reducedEffects {
                crumb.entity.removeFromParent()
                return true
            }
            let time = Float(age)
            crumb.entity.position = crumb.origin + time * crumb.velocity + [0, -0.22 * time * time, 0]
            crumb.entity.orientation = .init(angle: time * (crumb.velocity.x + 0.22), axis: [0, 0, 1])
            return false
        }
    }

    private static func material(at index: Int, solid: UInt8, in map: MobileDioramaTerrain) -> DioramaMaterial {
        guard solid != 0 else { return .earth }
        if map.initialSolid[index] == 0 { return .construction }
        if map.steel.indices.contains(index), map.steel[index] != 0 { return .steel }
        let offset = index * 4
        guard map.artwork.indices.contains(offset + 3), map.artwork[offset + 3] > 0 else { return .earth }
        let red = Int(map.artwork[offset]), green = Int(map.artwork[offset + 1]), blue = Int(map.artwork[offset + 2])
        return green > red + 5 && green > blue * 6 / 5 ? .turf : .earth
    }

    private func makeTerrainMesh(_ chunk: DioramaChunk) -> Entity {
        let entity = Entity()
        for (material, faces) in Dictionary(grouping: chunk.faces, by: \.material) {
            var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = []
            var uv: [SIMD2<Float>] = [], triangles: [UInt32] = []
            positions.reserveCapacity(faces.count * 4)
            normals.reserveCapacity(faces.count * 4)
            uv.reserveCapacity(faces.count * 4)
            triangles.reserveCapacity(faces.count * 6)
            for face in faces {
                let points = [face.a, face.b, face.c, face.d].map { SIMD3($0.x, -$0.y, $0.z) }
                guard points.contains(where: { $0.y >= plinthTopInField }) else { continue }
                let clipped = points.map { SIMD3($0.x, max($0.y, plinthTopInField), $0.z) }
                let cross = simd_cross(points[2] - points[0], points[1] - points[0])
                guard simd_length_squared(cross) > 0.000001 else { continue }
                let normal = simd_normalize(cross)
                let base = UInt32(positions.count)
                positions += clipped
                normals += face.vertexNormals?.map { SIMD3($0.x, -$0.y, $0.z) }
                    ?? Array(repeating: normal, count: 4)
                let tile: Float = material == .turf ? 31 : 53
                let axisLength = simd_abs(normal)
                let front = face.isFrontOf(x: Int(face.a.x), y: Int(face.a.y))
                uv += points.map { point in
                    if front || axisLength.z >= max(axisLength.x, axisLength.y) {
                        return .init((point.x + point.y * 0.13) / tile, (point.y + point.x * 0.047) / tile)
                    }
                    if axisLength.x >= axisLength.y { return .init((point.z + point.x * 0.23) / tile, point.y / tile) }
                    return .init(point.x / tile, (point.z + point.x * 0.064) / tile)
                }
                triangles += [base, base + 2, base + 1, base, base + 3, base + 2]
            }
            guard !triangles.isEmpty else { continue }
            var descriptor = MeshDescriptor()
            descriptor.positions = .init(positions)
            descriptor.normals = .init(normals)
            descriptor.textureCoordinates = .init(uv)
            descriptor.primitives = .triangles(triangles)
            guard let mesh = try? MeshResource.generate(from: [descriptor]) else { continue }
            let surface = ModelEntity(mesh: mesh, materials: [terrainMaterials[material] ?? DioramaCraft.clay])
            surface.components.set(DynamicLightShadowComponent(castsShadow: true))
            entity.addChild(surface)
        }
        return entity
    }

    private static func landmark(_ marker: MobileDioramaProp, section: DioramaSection) -> Entity? {
        let bounds = marker.bounds
        let width = Float(bounds.width), height = Float(bounds.height)
        let entity: Entity
        switch marker.kind {
        case .hatch: entity = DioramaLandmarks.hatch(width: width, height: height)
        case .exit: entity = DioramaLandmarks.exit(width: width, height: height)
        default: return nil
        }
        entity.position = [Float(bounds.x - Double(section.x)) + width / 2,
                           Float(Double(section.y) - bounds.y) - height, 0.72]
        return entity
    }
}
