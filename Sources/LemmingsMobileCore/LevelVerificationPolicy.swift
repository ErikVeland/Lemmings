import Foundation
import LemmingsAppCore
import NxlvKit

/// Presentation only. A proof describes the source or engine, never a player's run.
public enum LevelVerificationPolicy {
    public static func isShippedClassic(directory: URL, title: ClassicTitle?, bundle: Bundle = GameResources.bundle) -> Bool {
        let directory = normalise(directory)
        if GameStarterContent.isStarter(directory: directory) { return true }
        if title == .ohYesMoreLemmings,
           let ports = bundle.resourceURL?.appendingPathComponent("Ports"), normalise(ports).path == directory.path { return true }
        return BundledGameResources.classicDirectories(in: bundle).contains { normalise($0).path == directory.path }
    }

    public static func classic(isShipped: Bool, canonicalAlias: ClassicSourceIdentity.Alias?) -> LevelContentStatus {
        isShipped || canonicalAlias != nil ? .complete : .unverified
    }

    public static func classicFan(archive: URL, bundledFolder: URL? = GameResources.directory("LevelPacks")) -> LevelContentStatus {
        guard let bundledFolder, normalise(archive).deletingLastPathComponent().path == normalise(bundledFolder).path
        else { return .unverified }
        return .playable
    }

    /// Engine readiness for the original campaign; L2's evidence does not cover imported packs.
    public static func campaign(engine: LevelSourceEngine) -> LevelContentStatus? {
        switch engine {
        case .classic: nil
        case .lemmings2: .complete
        case .lemmings3, .neolemmix: .beta
        }
    }

    public static func sequelFan(engine: LevelSourceEngine) -> LevelContentStatus {
        engine == .lemmings3 ? .beta : .unverified
    }

    private static func normalise(_ url: URL) -> URL {
        url.resolvingSymlinksInPath().standardizedFileURL
    }
}
