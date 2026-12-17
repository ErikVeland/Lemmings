#if os(iOS) || os(tvOS)
import LemmingsGameArt
import LemmingsMobileCore
import NxlvKit
import Testing
import UIKit
@testable import LemmingsMobileUI

@MainActor struct MobileAccessibleControlsTests {
    @Test func playfieldHintMatchesThePlatform() {
        let field = MobilePlayfieldView(viewport: .init(levelSize: .init(width: 1600, height: 320),
            viewSize: .init(width: 400, height: 300), zoom: 2), automaticallyFitsViewport: false)
        #if os(tvOS)
        #expect(field.accessibilityHint == GameplayControlTip.assignment.text(for: .remote))
        #expect(!field.accessibilityTraits.contains(.allowsDirectInteraction))
        #else
        #expect(field.accessibilityHint != GameplayControlTip.assignment.text(for: .remote))
        #expect(field.accessibilityTraits.contains(.allowsDirectInteraction))
        #endif
    }

    @Test func mapReportsItsCurrentPosition() {
        let map = MobileMinimapView()
        map.levelSize = CGSize(width: 1000, height: 600)
        map.visible = CGRect(x: 0, y: 100, width: 1000, height: 200)
        map.onSeek = { [weak map] point in map?.visible.origin.y = point.y - 100 }
        #expect(map.accessibilityValue == "200")
        map.accessibilityIncrement()
        #expect(map.accessibilityValue == "300")
        map.visible = CGRect(origin: .zero, size: map.levelSize)
        #expect(map.accessibilityValue == nil)
        #expect(!map.accessibilityTraits.contains(.adjustable))
    }

    @Test func lockedRateRemainsReadableWithoutActiveButtons() throws {
        let size = MobileSize(width: 834, height: 1194)
        let hud = MobileHUDView(frame: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        let layout = MobileHUDLayout.make(container: size, safeArea: .init(), hasRate: true,
            skillCount: 1, supportsRewind: true, engineIdentifier: "neolemmix")
        for locked in [false, true, false] {
            let snapshot = MobileGameSnapshot(tick: 1, released: 1, total: 2, saved: 0, required: 1,
                remainingSeconds: nil, releaseRate: 46, releaseRateLimit: locked ? .locked : nil,
                isComplete: false, didWin: false, isEndingRun: false, skills: [.init(name: "Builder", count: 2)])
            hud.update(layout: layout, snapshot: snapshot, selectedSkill: 0, paused: true,
                speed: 1, endRunArmed: false, panel: nil)
            let targets = MobileHUDRenderer.targets(layout: layout, snapshot: snapshot,
                selectedSkill: 0, paused: true, speed: 1, endRunArmed: false)
            for delta in [-1, 1] {
                let target = try #require(targets.first { $0.action == .releaseRate(delta) })
                let point = CGPoint(x: target.inputFrame.midX, y: target.inputFrame.midY)
                let button = try #require(hud.subviews.compactMap { $0 as? UIButton }.first { $0.frame.contains(point) })
                let hit = hud.hitTest(point, with: nil)
                if locked {
                    #expect(hit == nil || hit === hud || hit === button)
                    #expect(button.accessibilityTraits.contains(.notEnabled))
                } else {
                    #expect(hit === button)
                }
                #expect(button.accessibilityLabel?.contains("46") == true)
                #expect(button.isEnabled == !locked)
                #expect(button.accessibilityActivate() == !locked)
                #expect((button.accessibilityCustomActions?.count ?? 0) == (locked ? 0 : 1))
                #expect(hud.pointerAction(at: point) == (locked ? nil : target.action))
            }
        }
    }
}
#endif
