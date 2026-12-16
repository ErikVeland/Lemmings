#if os(macOS)
import Foundation
import Testing
@testable import LemmingsLocal

struct PresentationMotionTests {
    @Test @MainActor func turningOnReduceMotionFinishesZoomOnceAndStopsTheOldTask() async {
        let animation = PrecisionZoomAnimation()
        var samples = [CGFloat]()
        animation.start(from: 1, to: 2, reduceMotion: false) { samples.append($0) }
        #expect(samples == [1])
        animation.finish()
        animation.finish()
        await Task.yield()
        #expect(samples == [1, 2])
        animation.start(from: 2, to: 1, reduceMotion: true) { samples.append($0) }
        #expect(samples == [1, 2, 1])
    }
}
#endif
