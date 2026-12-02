#if os(macOS)
import Foundation
import LemmingsAppCore
import LemmingsMobileCore
import NxlvKit

@MainActor struct SequelFanSelection {
    let pack: SequelFanPack
    let index: Int
    let population: Int
    let progress: SequelFanProgress

    init(pack: SequelFanPack, index: Int, population: Int? = nil) throws {
        guard pack.levels.indices.contains(index) else { throw RunRecoveryError.differentGame }
        let entry = pack.levels[index]
        guard entry.isAvailable else { throw SequelFanPack.Failure.missingObjects(entry.missingObjects) }
        let owner = ArcadeStore.shared.progressKey("Sequel Fan Progress")
        let ownerID = ArcadeStore.fingerprint(Data(owner.utf8))
        let folder = AppStorage.current().applicationSupport.appendingPathComponent("Sequel Fan Progress", isDirectory: true)
            .appendingPathComponent(ownerID, isDirectory: true)
        let progress = SequelFanProgress(pack: pack, storage: MobileStorage(directory: folder))
        self.pack = pack
        self.index = index
        self.progress = progress
        self.population = population ?? progress.population(at: index)
    }

    var entry: SequelFanPack.Level { pack.levels[index] }
    var checkpoint: SequelFanRunRecovery { .init(packID: pack.id, levelIndex: index, population: population) }
    var recordID: String { pack.id + "/" + entry.path }
    func fingerprint(root: URL) -> String { entry.fingerprint + ":" + TrolleyCapture.contentFingerprint(root: root) }

    static func restore(_ checkpoint: SequelFanRunRecovery) throws -> Self {
        let pack = try SequelFanPackStore.standard().pack(id: checkpoint.packID)
        return try Self(pack: pack, index: checkpoint.levelIndex, population: checkpoint.population)
    }
}
#endif
