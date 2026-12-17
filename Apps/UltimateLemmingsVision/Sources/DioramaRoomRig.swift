import ARKit
import Combine
import LemmingsDiorama
import Metal
import RealityKit
import simd
import UIKit

/// Ties the tabletop diorama to the real room: the key light follows the room's brightest
/// light, and a shadow-catching surface lets diorama shadows fall on the real table.
/// Everything here is visual. The engine, replays and saves never see room data.
@MainActor
final class DioramaRoomRig: ObservableObject {
    static let keyLightName = "diorama-key-light"

    private struct Table {
        /// World transform of the plane extent's centre. The plane normal is +Y.
        let centre: simd_float4x4
        let width: Float
        let depth: Float
    }

    private let session = ARKitSession()
    private var tracking: SpatialTrackingSession?
    private var anchorsReadable = false
    private var tasks: [Task<Void, Never>] = []
    private var tables: [UUID: Table] = [:]
    private var probes: [UUID: EnvironmentProbeAnchor] = [:]
    private var roomLight: (light: DioramaRoomLighting.Light, world: SIMD3<Float>)?
    private var lastProbeRead: TimeInterval = 0
    private var readingProbe = false
    private let catcher: ModelEntity
    private var authored: (direction: SIMD3<Float>, distance: Float, colour: SIMD3<Float>)?
    private var shown: (direction: SIMD3<Float>, colour: SIMD3<Float>)?
    private var footprintAge: Float = .infinity
    private var footprint = SIMD2<Float>(0.5, 0.3)
    private static let lightTarget = SIMD3<Float>(0, 0.11, 0)

    init() {
        catcher = ModelEntity(mesh: .generatePlane(width: 1, depth: 1),
                              materials: [OcclusionMaterial(receivesDynamicLighting: true)])
        catcher.name = "diorama-shadow-catcher"
    }

    func start() async {
        guard tracking == nil else { return }
        let tracking = SpatialTrackingSession()
        self.tracking = tracking
        let unavailable = await tracking.run(.init(tracking: [.plane]))
        anchorsReadable = !(unavailable?.anchor.contains(.plane) ?? false)
        let authorization = await session.requestAuthorization(for: [.worldSensing])
        guard authorization[.worldSensing] == .allowed else { return }
        var providers: [any DataProvider] = []
        let planes = PlaneDetectionProvider.isSupported ? PlaneDetectionProvider(alignments: [.horizontal]) : nil
        let light = EnvironmentLightEstimationProvider.isSupported ? EnvironmentLightEstimationProvider() : nil
        if let planes { providers.append(planes) }
        if let light { providers.append(light) }
        guard !providers.isEmpty else { return }
        do { try await session.run(providers) } catch { return }
        if let planes {
            tasks.append(Task { [weak self] in
                for await update in planes.anchorUpdates {
                    self?.receive(update)
                }
            })
        }
        if let light {
            tasks.append(Task { [weak self] in
                for await update in light.anchorUpdates {
                    guard let self else { return }
                    if update.event == .removed { probes[update.anchor.id] = nil } else { probes[update.anchor.id] = update.anchor }
                }
            })
        }
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks = []
        session.stop()
        if let tracking { Task { await tracking.stop() } }
        tracking = nil
        catcher.removeFromParent()
        tables = [:]
        probes = [:]
        roomLight = nil
    }

    func update(scene: DioramaScene, deltaTime: Float) {
        placeCatcher(scene: scene, deltaTime: deltaTime)
        steerKeyLight(scene: scene, deltaTime: deltaTime)
    }

    // MARK: - Tables and shadows

    private func receive(_ update: AnchorUpdate<PlaneAnchor>) {
        let anchor = update.anchor
        let isTable: Bool
        if #available(visionOS 26.0, *) { isTable = anchor.surfaceClassification == .table }
        else { isTable = anchor.classification == .table }
        guard update.event != .removed, isTable else {
            tables[anchor.id] = nil
            return
        }
        let extent = anchor.geometry.extent
        tables[anchor.id] = Table(centre: anchor.originFromAnchorTransform * extent.anchorFromExtentTransform,
                                  width: extent.width, depth: extent.height)
    }

    /// The table plane under the diorama, when the anchor's world position is known.
    private func table(under scene: DioramaScene) -> Table? {
        guard anchorsReadable else { return nil }
        let base = scene.root.position(relativeTo: nil)
        return tables.values.first { table in
            let local = table.centre.inverse * SIMD4<Float>(base, 1)
            return abs(local.y) < 0.06 && abs(local.x) <= table.width / 2 + 0.03 && abs(local.z) <= table.depth / 2 + 0.03
        }
    }

    private func placeCatcher(scene: DioramaScene, deltaTime: Float) {
        guard let holder = scene.root.parent else { return }
        if catcher.parent !== holder { holder.addChild(catcher) }
        let lift = matrix_float4x4(translation: [0, 0.001, 0])
        if let table = table(under: scene) {
            let size = matrix_float4x4(diagonal: [table.width, 1, table.depth, 1])
            catcher.setTransformMatrix(table.centre * lift * size, relativeTo: nil)
            return
        }
        // Without a measured table, catch shadows only near the plinth, which is on the table.
        footprintAge += deltaTime
        if footprintAge > 1 {
            footprintAge = 0
            let bounds = scene.root.visualBounds(relativeTo: scene.root)
            if !bounds.isEmpty {
                footprint = simd_min([bounds.extents.x, bounds.extents.z] + 0.16, [1.2, 1.2])
            }
        }
        let size = matrix_float4x4(diagonal: [footprint.x, 1, footprint.y, 1])
        catcher.setTransformMatrix(lift * size, relativeTo: scene.root)
    }

    // MARK: - Key light

    private func steerKeyLight(scene: DioramaScene, deltaTime: Float) {
        guard let key = scene.root.findEntity(named: Self.keyLightName) as? DirectionalLight else { return }
        if authored == nil {
            let offset = key.position - Self.lightTarget
            var red: CGFloat = 1, green: CGFloat = 1, blue: CGFloat = 1, alpha: CGFloat = 1
            key.light.color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            authored = (simd_normalize(offset), simd_length(offset), [Float(red), Float(green), Float(blue)])
        }
        guard let authored else { return }
        readProbeIfDue(near: scene)
        var direction = authored.direction, colour = authored.colour
        if anchorsReadable, let roomLight {
            let local = simd_normalize(scene.root.convert(direction: roomLight.world, from: nil))
            direction = DioramaRoomLighting.keyDirection(room: local, authored: authored.direction,
                                                         weight: 0.75 * roomLight.light.confidence,
                                                         minimumElevation: .pi / 6)
            colour = simd_mix(authored.colour, roomLight.light.colour, .init(repeating: 0.5 * roomLight.light.confidence))
        }
        let ease = 1 - exp(-deltaTime / 1.2)
        let previous = shown ?? (authored.direction, authored.colour)
        let next = (simd_normalize(simd_mix(previous.direction, direction, .init(repeating: ease))),
                    simd_mix(previous.colour, colour, .init(repeating: ease)))
        shown = next
        key.look(at: Self.lightTarget, from: Self.lightTarget + next.0 * authored.distance, relativeTo: scene.root)
        key.light.color = UIColor(red: CGFloat(next.1.x), green: CGFloat(next.1.y), blue: CGFloat(next.1.z), alpha: 1)
    }

    private func readProbeIfDue(near scene: DioramaScene) {
        let now = Date.timeIntervalSinceReferenceDate
        guard !readingProbe, now - lastProbeRead > 1, anchorsReadable, !probes.isEmpty else { return }
        let base = scene.root.position(relativeTo: nil)
        guard let probe = probes.values.min(by: {
            simd_distance($0.originFromAnchorTransform.columns.3.xyz, base)
                < simd_distance($1.originFromAnchorTransform.columns.3.xyz, base)
        }) else { return }
        lastProbeRead = now
        readingProbe = true
        Task { [weak self] in
            let cube = await Self.readCube(probe)
            guard let self else { return }
            readingProbe = false
            guard let cube, let light = DioramaRoomLighting.dominantLight(faces: cube.faces, size: cube.size) else {
                roomLight = nil
                return
            }
            let rotation = simd_float3x3(probe.originFromAnchorTransform.columns.0.xyz,
                                         probe.originFromAnchorTransform.columns.1.xyz,
                                         probe.originFromAnchorTransform.columns.2.xyz)
            roomLight = (light, simd_normalize(rotation * light.direction))
        }
    }

    /// Copies a small mip of the probe's cube map to the CPU as linear RGB.
    private nonisolated static func readCube(_ probe: EnvironmentProbeAnchor) async -> (faces: [[SIMD3<Float>]], size: Int)? {
        guard let texture = probe.environmentTexture, texture.textureType == .typeCube,
              let queue = texture.device.makeCommandQueue() else { return nil }
        let bytesPerPixel: Int
        switch texture.pixelFormat {
        case .rgba16Float: bytesPerPixel = 8
        case .rgba32Float: bytesPerPixel = 16
        case .rgba8Unorm, .rgba8Unorm_srgb, .bgra8Unorm, .bgra8Unorm_srgb: bytesPerPixel = 4
        default: return nil
        }
        let levels = max(1, texture.mipmapLevelCount)
        var level = 0
        while level + 1 < levels, texture.width >> (level + 1) >= 16 { level += 1 }
        let size = max(1, texture.width >> level)
        let rowBytes = size * bytesPerPixel, faceBytes = rowBytes * size
        guard let buffer = texture.device.makeBuffer(length: faceBytes * 6, options: .storageModeShared),
              let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() else { return nil }
        for face in 0..<6 {
            blit.copy(from: texture, sourceSlice: face, sourceLevel: level, sourceOrigin: .init(),
                      sourceSize: .init(width: size, height: size, depth: 1), to: buffer,
                      destinationOffset: face * faceBytes, destinationBytesPerRow: rowBytes,
                      destinationBytesPerImage: faceBytes)
        }
        blit.endEncoding()
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            commands.addCompletedHandler { _ in done.resume() }
            commands.commit()
        }
        guard commands.status == .completed else { return nil }
        let step = max(1, size / 32), sampled = size / step
        let format = texture.pixelFormat
        let bytes = buffer.contents()
        let faces: [[SIMD3<Float>]] = (0..<6).map { face in
            (0..<(sampled * sampled)).map { index in
                let offset = face * faceBytes + (index / sampled * step) * rowBytes + (index % sampled * step) * bytesPerPixel
                let pixel = bytes.advanced(by: offset)
                switch format {
                case .rgba16Float:
                    let half = pixel.assumingMemoryBound(to: Float16.self)
                    return [Float(half[0]), Float(half[1]), Float(half[2])]
                case .rgba32Float:
                    let full = pixel.assumingMemoryBound(to: Float.self)
                    return [full[0], full[1], full[2]]
                default:
                    let byte = pixel.assumingMemoryBound(to: UInt8.self)
                    let rgb: SIMD3<Float> = format == .bgra8Unorm || format == .bgra8Unorm_srgb
                        ? [Float(byte[2]), Float(byte[1]), Float(byte[0])] : [Float(byte[0]), Float(byte[1]), Float(byte[2])]
                    let unit = rgb / 255
                    return unit * unit
                }
            }
        }
        return (faces, sampled)
    }
}

private extension SIMD4 where Scalar == Float {
    var xyz: SIMD3<Float> { [x, y, z] }
}

private extension matrix_float4x4 {
    init(translation: SIMD3<Float>) {
        self = matrix_identity_float4x4
        columns.3 = [translation.x, translation.y, translation.z, 1]
    }
}
