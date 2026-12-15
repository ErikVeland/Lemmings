import Foundation

public enum GameLoadingIntroModules {
    public static let maximumModuleBytes = 128 * 1024

    public static func urls(in storage: AppStorage = .current(),
                            activeResources: URL? = GameResources.resourceURL) -> [URL] {
        let properties: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        let roots = [activeResources, storage.resources, storage.applicationSupport].compactMap { $0 }
        var seenFolders = Set<URL>()
        var seenFiles = Set<URL>()
        return roots.flatMap { root -> [URL] in
            let folder = root.appendingPathComponent("LoadingIntros", isDirectory: true)
                .resolvingSymlinksInPath().standardizedFileURL
            guard seenFolders.insert(folder).inserted else { return [] }
            let files = (try? FileManager.default.contentsOfDirectory(at: folder,
                includingPropertiesForKeys: Array(properties), options: [.skipsHiddenFiles])) ?? []
            return files.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { candidate in
                guard candidate.pathExtension.lowercased() == "mod",
                      let info = try? candidate.resourceValues(forKeys: properties),
                      info.isRegularFile == true, info.isSymbolicLink != true,
                      let size = info.fileSize, (1...maximumModuleBytes).contains(size) else { return nil }
                let file = candidate.standardizedFileURL
                guard seenFiles.insert(file).inserted else { return nil }
                return file
            }
        }
    }
}
