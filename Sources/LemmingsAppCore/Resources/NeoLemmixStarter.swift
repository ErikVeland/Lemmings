import Foundation
import NxlvKit

public enum NeoLemmixStarter {
    public static let directoryName = "NeoLemmix_Introduction_Pack"
    public static let title = "NeoLemmix Introduction Pack"
    public static let levelCount = 120

    public static func root(in resources: URL? = Bundle.main.resourceURL) -> URL? {
        guard let root = resources?.appendingPathComponent("NeoLemmix", isDirectory: true),
              ["levels/\(directoryName)/levels.nxmi", "styles/default", "License.txt"].allSatisfy({
                  FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path)
              }) else { return nil }
        return root
    }

    public static func source(in resources: URL? = Bundle.main.resourceURL) -> NeoLemmixLibrary.Source? {
        root(in: resources).map { root in
            .init(levelsRoot: root.appendingPathComponent("levels/\(directoryName)", isDirectory: true),
                  stylesRoot: root.appendingPathComponent("styles", isDirectory: true))
        }
    }

    public static func librarySource(in resources: URL? = Bundle.main.resourceURL) -> NeoLemmixLibrary.Source? {
        root(in: resources).map { root in
            .init(levelsRoot: root.appendingPathComponent("levels", isDirectory: true),
                  stylesRoot: root.appendingPathComponent("styles", isDirectory: true),
                  hasPartialStyles: true)
        }
    }

    public static func pack(in resources: URL? = Bundle.main.resourceURL) -> NeoLemmixLibrary.Pack? {
        guard let source = source(in: resources),
              let pack = NeoLemmixLibrary.discover([source]).first,
              pack.pack.title == title, pack.pack.levels.count == levelCount,
              pack.stylesRoots.count == levelCount else { return nil }
        return pack
    }
}
