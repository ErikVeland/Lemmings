#if os(macOS)
import AppKit
import LemmingsGameArt
import NxlvKit

enum MacNukeArtwork {
    static func image(from artwork: ClassicMacArtwork) -> NSImage? {
        GameMacNukeArtwork.image(from: artwork).map { image in
            NSImage(cgImage: image, size: CGSize(width: image.width, height: image.height))
        }
    }

    static func foreground(from artwork: ClassicMacArtwork) -> [UInt32]? {
        GameMacNukeArtwork.foreground(from: artwork)
    }
}
#endif
