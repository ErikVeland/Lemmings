import CoreGraphics
import LemmingsMobileCore

public enum Lemmings3PanelArt {
    public static func skillGlyph(in panel: CGImage, index: Int) -> CGImage? {
        guard (0..<5).contains(index) else { return nil }
        let scaleX = CGFloat(panel.width) / 320
        let scaleY = CGFloat(panel.height) / 40
        guard let tile = panel.cropping(to: CGRect(x: CGFloat(index * 35) * scaleX, y: 0, width: 35 * scaleX, height: 40 * scaleY)),
              let original = MobileSkillArtwork.pixelFrame(tile),
              let frame = try? original.sampled(maximumWidth: 35, maximumHeight: 40),
              let sprite = MobileSkillArtwork.chroniclesSkillArt(frame) else { return nil }
        return MobileBitmapRenderer.image(sprite)
    }
}
