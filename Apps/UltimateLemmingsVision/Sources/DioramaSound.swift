import Foundation
import NxlvKit
import RealityKit

@MainActor
final class DioramaSound {
    private var resources: [String: AudioFileResource] = [:]
    func play(_ cues: [PositionedSoundCue], in field: Entity, left: Int, top: Int) {
        var started = 0
        for cue in cues {
            let sound: String
            switch cue.effect {
            case .assignSkill: sound = "assign"
            case .brickPlace, .hitSteel, .toolPickup, .projectileLaunch, .trampolineBounce: sound = "place"
            case .doorOpen, .letsGo: sound = "hatch"
            case .exitLevel, .yippee: sound = "exit"
            case .splat, .trapTrigger, .explode, .drown, .vaporize: sound = "hazard"
            default: continue
            }
            let name = (DioramaPlay.isLemmix ? "wildwoods-" : "") + sound
            if resources[name] == nil {
                resources[name] = try? AudioFileResource.load(named: name + ".wav", in: .main)
            }
            guard let resource = resources[name] else { continue }
            let emitter = Entity()
            if let point = cue.point {
                emitter.position = [Float(point.x) - Float(left), Float(top) - Float(point.y), 0]
            }
            emitter.spatialAudio = SpatialAudioComponent(gain: -10)
            field.addChild(emitter)
            emitter.playAudio(resource)
            started += 1
            Task { @MainActor [weak emitter] in
                try? await Task.sleep(for: .milliseconds(400))
                emitter?.removeFromParent()
            }
            if started == 5 { break }
        }
    }
}
