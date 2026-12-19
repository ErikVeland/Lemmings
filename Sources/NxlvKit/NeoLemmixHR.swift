import CoreGraphics
import Foundation
import ImageIO

/// HR artwork is optional. Resolve it only after choosing the style and alias for the standard file.
public enum NeoLemmixHR {
    /// Decode a companion sheet only when its first HR frame is requested.
    public final class Sheet {
        private let url: URL
        private let style: URL
        private let standard: CGImage
        private lazy var companion = NeoLemmixHR.image(for: url, in: style,
                                                        width: standard.width, height: standard.height)

        public init(_ standard: CGImage, url: URL, style: URL) {
            self.standard = standard
            self.url = url
            self.style = style
        }

        public func crop(_ rect: CGRect, highResolution: Bool) -> (image: CGImage, scale: Int)? {
            if highResolution, let companion,
               let image = companion.cropping(to: rect.applying(.init(scaleX: 2, y: 2))) {
                return (image, 2)
            }
            return standard.cropping(to: rect).map { ($0, 1) }
        }
    }

    public static func image(for url: URL, in style: URL, width: Int, height: Int,
                             limits: NxlvRendererLimits = .init()) -> CGImage? {
        let folder = url.deletingLastPathComponent().lastPathComponent
        guard ["terrain", "lemmings"].contains(folder.lowercased()),
              width > 0, height > 0,
              width <= limits.maximumGraphicDimension / 2, height <= limits.maximumGraphicDimension / 2,
              width <= limits.maximumGraphicPixels / 4 / height else { return nil }
        let root = style.standardizedFileURL.resolvingSymlinksInPath()
        let high = root.appendingPathComponent(folder + "-hr").appendingPathComponent(url.lastPathComponent)
            .standardizedFileURL.resolvingSymlinksInPath()
        guard high.pathComponents.starts(with: root.pathComponents),
              let info = try? high.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              info.isRegularFile == true, let size = info.fileSize, size <= limits.maximumGraphicFileBytes,
              let source = CGImageSourceCreateWithURL(high as CFURL, nil),
              CGImageSourceGetType(source) as String? == "public.png", CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              properties[kCGImagePropertyPixelWidth] as? Int == width * 2,
              properties[kCGImagePropertyPixelHeight] as? Int == height * 2,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == width * 2, image.height == height * 2 else { return nil }
        return image
    }
}
