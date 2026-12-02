import AppKit
import CoreGraphics
import Foundation
import ImageIO
import LemmingsMobileCore
import Metal
import NxlvKit
import RealityKit
import UniformTypeIdentifiers

private struct CaptureFailure: LocalizedError {
    let errorDescription: String?

    init(_ message: String) { errorDescription = message }
}

@main
struct ClayCutCapture {
    @MainActor
    static func main() {
        do {
            let arguments = CommandLine.arguments
            guard arguments.count == 3 || arguments.count == 4 else {
                throw CaptureFailure("Pass an output directory, a temporary save directory and an optional movie frame directory.")
            }
            let output = URL(fileURLWithPath: arguments[1], isDirectory: true)
            let storage = MobileStorage(directory: URL(fileURLWithPath: arguments[2], isDirectory: true))
            try capture(output: output, storage: storage)
            if arguments.count == 4 {
                try recordMotion(in: URL(fileURLWithPath: arguments[3], isDirectory: true), storage: storage)
            }
        } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            Foundation.exit(1)
        }
    }

    @MainActor
    private static func capture(output: URL, storage: MobileStorage) throws {
        let play = DioramaPlay(storage: storage)
        play.sound = false
        play.start()
        guard let game = play.session, let initial = game.dioramaTerrain,
              let digger = ClassicSkill.allCases.firstIndex(of: .digger) else {
            throw CaptureFailure("Could not open The Clay Cut with Digger available.")
        }
        let scene = DioramaScene()
        scene.update(play, onTable: false, reducedEffects: false)
        let studio = try OffscreenCamera(scene: scene)
        let interval = 1 / game.ticksPerSecond

        func refreshScene() {
            scene.update(play, onTable: false, reducedEffects: false)
            // Compare complete poses at the current engine tick. Substeps keep the secondary motion responsive.
            for _ in 0..<4 { scene.advance(deltaTime: interval / 4) }
        }

        play.togglePlay()
        var walker: MobileDioramaActor?
        var walkFrames = Set<Int>()
        for _ in 0..<400 {
            let first = game.dioramaActors.first
            if let first, first.action == ClassicLemmingPose.walking.rawValue {
                walkFrames.insert(first.animationFrame)
                if canDig(first, skill: digger, in: game) {
                    walker = first
                    break
                }
            }
            play.tick()
            refreshScene()
        }
        guard let walker, walkFrames == Set(0..<8) else {
            throw CaptureFailure("No eligible walker reached the cut with the complete eight-frame walk cycle.")
        }
        try studio.overview(to: output.appendingPathComponent("01 Before Digging.png"))
        try studio.closeUp(on: walker, to: output.appendingPathComponent("02 Wool Puppet.png"))

        try assignDigger(to: walker, skill: digger, in: play)
        refreshScene()

        var firstCutTick: Int?
        var recordedDigger = false
        var recordedShaft = false
        for _ in 0..<1_800 where !game.isSimulationComplete {
            play.tick()
            refreshScene()
            guard let tick = play.snapshot?.tick else { throw CaptureFailure("Timing disappeared during play.") }
            if firstCutTick == nil, let map = game.dioramaTerrain, map.solid != initial.solid {
                firstCutTick = tick
                try verifyCut(play: play, game: game, initial: initial.solid, cut: map.solid, storage: storage)
                refreshScene()
                try studio.overview(to: output.appendingPathComponent("03 First Cut.png"))
            }
            guard let firstCutTick else { continue }
            if !recordedDigger, tick >= firstCutTick + 26,
               let worker = game.dioramaActors.first(where: { $0.id == walker.id && $0.action == ClassicLemmingPose.digging.rawValue }) {
                try studio.closeUp(on: worker, to: output.appendingPathComponent("04 Digger.png"))
                recordedDigger = true
            }
            if !recordedShaft, game.dioramaActors.contains(where: {
                $0.action == ClassicLemmingPose.falling.rawValue && abs($0.foot.x - walker.foot.x) <= 12
                    && $0.foot.y >= 80 && $0.foot.y <= 112
            }) {
                try studio.overview(to: output.appendingPathComponent("05 Open Shaft.png"))
                recordedShaft = true
            }
        }

        guard let firstCutTick, let finalTerrain = game.dioramaTerrain, recordedDigger, recordedShaft else {
            throw CaptureFailure("The route did not produce the expected dig and fall.")
        }
        let removed = zip(initial.solid, finalTerrain.solid).count { $0 != 0 && $1 == 0 }
        guard removed > 0 else { throw CaptureFailure("The cut did not persist after rescue.") }
        guard let result = play.snapshot, result.didWin, result.saved == result.required, result.saved == 8 else {
            throw CaptureFailure("The route did not rescue all eight lemmings.")
        }
        print("Saw walk frames 0 through 7. The first cut opened at tick \(firstCutTick). The dig removed \(removed) cells.")
        print("Paused, stepped back through the cut, stepped forward, and reopened an isolated checkpoint.")
        print("Rescued \(result.saved)/\(result.required) at tick \(result.tick).")
    }

    @MainActor
    private static func recordMotion(in frames: URL, storage: MobileStorage) throws {
        let play = DioramaPlay(storage: storage)
        play.sound = false
        play.start()
        guard let game = play.session, let digger = ClassicSkill.allCases.firstIndex(of: .digger) else {
            throw CaptureFailure("Could not open a fresh run for the movie.")
        }
        play.togglePlay()
        var walker: MobileDioramaActor?
        for _ in 0..<400 {
            if let first = game.dioramaActors.first, first.action == ClassicLemmingPose.walking.rawValue,
               first.foot.x >= 128 {
                walker = first
                break
            }
            play.tick()
        }
        guard let walker else { throw CaptureFailure("No walker reached the start of the movie.") }

        let frameDuration = 1.0 / 24
        let tickDuration = 1 / game.ticksPerSecond
        let scene = DioramaScene()
        scene.update(play, onTable: false, reducedEffects: false)
        let studio = try OffscreenCamera(scene: scene, width: 1_080, height: 720, frameDuration: frameDuration)
        var sceneTime = 0.0
        var nextTick = tickDuration
        var assigned = false
        var sawDigging = false
        var focus: SIMD3<Float>?
        for frame in 0..<180 {
            let frameTime = Double(frame) * frameDuration
            while nextTick <= frameTime {
                scene.advance(deltaTime: nextTick - sceneTime)
                if !assigned, let actor = game.dioramaActors.first(where: { $0.id == walker.id }),
                   canDig(actor, skill: digger, in: game) {
                    try assignDigger(to: actor, skill: digger, in: play)
                    assigned = true
                }
                play.tick()
                scene.update(play, onTable: false, reducedEffects: false)
                sceneTime = nextTick
                nextTick += tickDuration
            }
            scene.advance(deltaTime: frameTime - sceneTime)
            sceneTime = frameTime
            let url = frames.appendingPathComponent(String(format: "frame-%04d.png", frame))
            if frameTime >= 2.2, let actor = game.dioramaActors.first(where: { $0.id == walker.id }) {
                let point = studio.subjectPoint(for: actor)
                let previousFocus = focus ?? point
                let tracked = previousFocus + (point - previousFocus) * 0.18
                focus = tracked
                try studio.detail(at: tracked, direction: actor.direction, distance: 1.48, to: url)
                sawDigging = sawDigging || actor.action == ClassicLemmingPose.digging.rawValue
            } else {
                try studio.overview(to: url)
            }
        }
        guard assigned, sawDigging else { throw CaptureFailure("The movie did not show the live dig.") }
        print("Rendered 180 motion frames at 24 frames per second.")
    }

    @MainActor
    private static func canDig(_ actor: MobileDioramaActor, skill: Int, in game: any MobileGameSession) -> Bool {
        actor.foot.x >= 158 && game.targetCandidates(for: skill).contains(where: { $0.id == actor.id && $0.assignment == .eligible })
    }

    @MainActor
    private static func assignDigger(to actor: MobileDioramaActor, skill: Int, in play: DioramaPlay) throws {
        play.chooseSkill(skill)
        play.hit(actor.id)
        if play.lastAssignment != actor.id, play.choices.contains(actor.id) { play.assign(actor.id) }
        guard play.lastAssignment == actor.id, play.snapshot?.skills[skill].count == 1 else {
            throw CaptureFailure("Digger did not commit through the spatial play controller.")
        }
        play.chooseSkill(skill)
        if play.paused { play.togglePlay() }
    }

    @MainActor
    private static func verifyCut(play: DioramaPlay, game: any MobileGameSession, initial: [UInt8],
                                  cut: [UInt8], storage: MobileStorage) throws {
        let tick = play.snapshot?.tick
        let actors = game.dioramaActors
        play.pause()
        play.tick()
        guard play.snapshot?.tick == tick, game.dioramaTerrain?.solid == cut else {
            throw CaptureFailure("Pause did not keep the current cut.")
        }

        play.save()
        let reopened = DioramaPlay(storage: storage)
        guard reopened.resume(), reopened.paused, reopened.snapshot?.tick == tick,
              reopened.session?.dioramaActors == actors, reopened.session?.dioramaTerrain?.solid == cut else {
            throw CaptureFailure("The isolated saved run did not reopen with the same cut and actors.")
        }

        play.step(forward: false)
        guard let tick, play.snapshot?.tick == tick - 1, game.dioramaTerrain?.solid == initial else {
            throw CaptureFailure("The previous simulation step did not restore the intact clay.")
        }
        play.step(forward: true)
        guard play.snapshot?.tick == tick, game.dioramaTerrain?.solid == cut, game.dioramaActors == actors else {
            throw CaptureFailure("The next simulation step did not reproduce the same cut.")
        }
        play.togglePlay()
    }
}

@MainActor
private final class OffscreenCamera {
    private let scene: DioramaScene
    private let renderer: RealityRenderer
    private let camera = PerspectiveCamera()
    private let texture: any MTLTexture
    private let width: Int
    private let height: Int
    private let frameDuration: TimeInterval
    private let stageCenter: SIMD3<Float>
    private let stageDistance: Float

    init(scene: DioramaScene, width: Int = 1_440, height: Int = 960, frameDuration: TimeInterval = 1 / 60) throws {
        self.scene = scene
        self.width = width
        self.height = height
        self.frameDuration = frameDuration
        renderer = try RealityRenderer()
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb,
            width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let device = MTLCreateSystemDefaultDevice(), let texture = device.makeTexture(descriptor: descriptor) else {
            throw CaptureFailure("A Metal render target is unavailable.")
        }
        self.texture = texture
        let bounds = scene.root.visualBounds(relativeTo: nil)
        guard bounds.extents.x > 0 else { throw CaptureFailure("The loaded scene has no visible terrain.") }
        stageCenter = bounds.center
        let verticalField: Float = 36 * .pi / 180
        stageDistance = max(bounds.extents.y, bounds.extents.x * Float(height) / Float(width))
            / (2 * tan(verticalField / 2)) * 1.17

        let desk = ModelEntity(mesh: .generateBox(size: [2.8, 0.07, 1.8]),
            materials: [SimpleMaterial(color: NSColor(red: 0.30, green: 0.21, blue: 0.14, alpha: 1),
                                       roughness: 0.82, isMetallic: false)])
        desk.position = [bounds.center.x, bounds.min.y - 0.035, bounds.center.z - 0.20]
        renderer.cameraSettings.colorBackground = .color(CGColor(red: 0.26, green: 0.23, blue: 0.20, alpha: 1))
        camera.camera.fieldOfViewInDegrees = 36
        camera.camera.near = 0.009
        renderer.entities.append(contentsOf: [desk, scene.root, camera])
        renderer.activeCamera = camera
    }

    func overview(to url: URL) throws {
        camera.look(at: stageCenter, from: stageCenter + [0.15, 0.18, 1] * stageDistance, relativeTo: nil)
        try write(to: url)
    }

    func closeUp(on actor: MobileDioramaActor, to url: URL) throws {
        try detail(at: subjectPoint(for: actor), direction: actor.direction, distance: 1, to: url)
    }

    func subjectPoint(for actor: MobileDioramaActor) -> SIMD3<Float> {
        scene.field.convert(position: [Float(actor.foot.x), 4.3 - Float(actor.foot.y), 0], to: nil)
    }

    func detail(at point: SIMD3<Float>, direction: Int, distance: Float, to url: URL) throws {
        camera.look(at: point, from: point + [0.038 * Float(direction), 0.013, 0.062] * distance, relativeTo: nil)
        try write(to: url)
    }

    private func write(to url: URL) throws {
        let target = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: texture))
        let finished = DispatchSemaphore(value: 0)
        try renderer.updateAndRender(deltaTime: frameDuration, cameraOutput: target,
                                     onComplete: { _ in finished.signal() })
        guard finished.wait(timeout: .now() + 15) == .success else {
            throw CaptureFailure("The offscreen renderer timed out.")
        }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&pixels, bytesPerRow: width * 4,
                         from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let format = CGBitmapInfo.byteOrder32Little.union(.init(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: space, bitmapInfo: format, provider: provider,
                                  decode: nil, shouldInterpolate: true, intent: .defaultIntent),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CaptureFailure("Could not prepare \(url.lastPathComponent).")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw CaptureFailure("Could not write \(url.lastPathComponent).")
        }
    }
}
