import Foundation
import LemmingsAppCore

/**
 * Keeps complete player-owned resource imports outside the mobile application.
 */
public enum MobileResourceAccess {
    public static var isStore: Bool { Bundle.main.object(forInfoDictionaryKey: "UltimateLemmixStore") as? Bool == true }

    public static var library: OwnedResourceLibrary? {
        guard let resources = Bundle.main.resourceURL,
              let support = FileManager.default.urls(for: MobileStorage.localDirectory, in: .userDomainMask).first else { return nil }
        let name = isStore ? "Ultimate Lemmix" : "Ultimate Lemmings"
        return OwnedResourceLibrary(root: support.appendingPathComponent(name + "/ResourceBundles", isDirectory: true),
                                    bundledResources: resources)
    }

    /// The active resource tree is validated by the normal importer and startup restoration.
    /// Require the actual original campaign/artwork payloads, rather than a saved installation
    /// flag, a starter level, fan runtime or one imported game. Bundled preservation resources
    /// satisfy the same check without asking the player to convert again.
    public static let conversionRequiredResources = [
        "Ports/lemmings_dos_1991-07-30/MAIN.DAT",
        "Ports/lemmings_dos_1991-07-30/LEVEL000.DAT",
        "Ports/lemmings_dos_1991-07-30/LEVEL009.DAT",
        "Ports/Lemm2/VLEMMS.DAT",
        "Ports/Lemm2/STYLES/CLASSIC.DAT",
        "Ports/LEM3CD/GRAPHICS/TRIBE004.IND",
        "Ports/LEM3CD/GRAPHICS/TRIBE005.IND",
        "Ports/LEM3CD/GRAPHICS/TRIBE010.IND",
        "MacArtwork/lemmings/manifest.json"
    ]

    public static func completeOriginalConversion(contains: (String) -> Bool = { GameResources.file($0) != nil }) -> Bool {
        conversionRequiredResources.allSatisfy(contains)
    }

    public static var hasOriginalGameData: Bool {
        guard let store = try? MobileContentStore() else { return false }
        return MobileGameDataKind.allCases.contains { kind in
            guard let directory = store.resolvedDataDirectory(for: kind) else { return false }
            return kind != .classic || !GameStarterContent.isStarter(directory: directory)
        }
    }

    /**
     * Restores an immutable merged bundle, retaining the current app's trusted metadata.
     */
    public static func restoredBundleURL() throws -> URL? {
        guard let library else { return nil }
        return try library.refreshBaseIfNeeded()?.bundleURL ?? library.installedBundleURL()
    }
}
