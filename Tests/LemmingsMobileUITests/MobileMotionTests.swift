import Foundation
import LemmingsGameArt
import NxlvKit
import Testing

struct MobileMotionTests {
    @Test func eitherMotionRequestStopsSpeedAndDepthWithoutChangingFlashesOrPlayerSettings() {
        for game in [true, false] {
            for system in [true, false] {
                for flashes in [true, false] {
                    let saved = ClassicSettings(reduceMotion: game, reduceFlashes: flashes, fullScreenHDRFlashes: true)
                    let visual = saved.presentation(systemReduceMotion: system)
                    let reduced = system || game
                    #expect(visual.speedEffectsEnabled == !reduced)
                    #expect(visual.explosionEffectsEnabled == !flashes)
                    #expect(visual.cinematicExplosionsEnabled == (!reduced && !flashes))
                    #expect(visual.variableSpeedEnabled == saved.variableSpeedEnabled)
                    #expect(saved.reduceMotion == game && visual.reduceFlashes == flashes)
                    let geometry = LevelCoverArt.geometry(for: .init(width: 800, height: 380))
                    let side = LevelCoverArt.placement(offset: 1, selected: false, geometry: geometry, reduceMotion: visual.reduceMotion)
                    let centre = LevelCoverArt.placement(offset: 0, selected: true, geometry: geometry, reduceMotion: visual.reduceMotion)
                    #expect((side.angle == 0 && side.depth == 0 && centre.scale == side.scale) == reduced)
                    let end = LevelCoverArt.releaseIndex(position: 2.2, velocity: -10 * geometry.nearPitch,
                        pitch: geometry.nearPitch, reduceMotion: visual.reduceMotion)
                    #expect(end == (reduced ? 2 : 4))
                }
            }
        }
    }
}
