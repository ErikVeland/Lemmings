import Foundation
import NxlvKit
import RealityKit

@MainActor
final class DioramaSound {
    private var resources: [String: AudioFileResource] = [:]

    func playCut(in field: Entity, at point: SIMD3<Float>) {
        play("cut", in: field, at: point)
    }

    func play(_ cues: [PositionedSoundCue], in field: Entity, left: Int, top: Int) {
        for cue in cues.prefix(5) {
            let sound: String
            switch cue.effect {
            case .assignSkill: sound = "assign"
            case .brickPlace, .hitSteel, .toolPickup: sound = "place"
            case .doorOpen, .letsGo: sound = "hatch"
            case .exitLevel, .yippee: sound = "exit"
            case .splat, .trapTrigger, .explode, .drown, .vaporize: sound = "hazard"
            default: continue
            }
            let position = cue.point.map { SIMD3(Float($0.x) - Float(left), Float(top) - Float($0.y), 0) } ?? .zero
            play(sound, in: field, at: position)
        }
    }

    private func play(_ sound: String, in field: Entity, at point: SIMD3<Float>) {
        guard ProcessInfo.processInfo.environment["LEMMINGS_TEST_AUDIO"] != "muted" else { return }
        if resources[sound] == nil {
            resources[sound] = try? AudioFileResource.load(named: sound + ".wav", in: .main)
        }
        guard let resource = resources[sound] else { return }
        let emitter = Entity()
        emitter.position = point
        emitter.spatialAudio = SpatialAudioComponent(gain: -11)
        field.addChild(emitter)
        emitter.playAudio(resource)
        Task { @MainActor [weak emitter] in
            try? await Task.sleep(for: .milliseconds(400))
            emitter?.removeFromParent()
        }
    }
}
