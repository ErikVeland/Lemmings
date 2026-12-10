import Foundation
import NxlvKit

/// Reads existing record identities without minting, renaming, or migrating saved records.
public enum FanProgressAddress {
    public static func classic(_ conditions: TrolleyConditions, catalogueID: String, archiveName: String?,
                               entryKey: String, archiveRevisionPrefix: String?) -> Bool {
        guard conditions.gameID == "fan",
              conditions.packID == catalogueID || conditions.packID == archiveName else { return false }
        if conditions.levelID == entryKey { return true }
        if let divider = entryKey.lastIndex(of: "#") {
            let section = entryKey[entryKey.index(after: divider)...]
            if conditions.levelID == String(entryKey[..<divider]) + ":" + (section == "-1" ? "whole-file" : String(section)) {
                return true
            }
        }
        let parts = conditions.levelID.split(separator: "/", maxSplits: 3)
        guard let archiveRevisionPrefix, parts.count == 4 else { return false }
        return parts[0] == "fan" && parts[1] == Substring(catalogueID) &&
            parts[2] == Substring(archiveRevisionPrefix) && parts[3] == Substring(entryKey)
    }

    /// Desktop saved a member path; mobile saved an ordinal and a bound fingerprint.
    /// Neither path nor position alone lets an edited or reordered pack inherit a clear.
    public struct Sequel: Sendable {
        public let engine: LevelSourceEngine
        public let packID: String
        public let path: String
        public let entryFingerprint: String
        public let index: Int
        public let mobileFingerprint: String?

        public init(engine: LevelSourceEngine, packID: String, path: String, entryFingerprint: String,
                    index: Int, mobileFingerprint: String?) {
            self.engine = engine
            self.packID = packID
            self.path = path
            self.entryFingerprint = entryFingerprint
            self.index = index
            self.mobileFingerprint = mobileFingerprint
        }

        public func matches(_ conditions: TrolleyConditions) -> Bool {
            guard conditions.gameID == engine.rawValue, conditions.packID == packID else { return false }
            if conditions.levelID == path,
               conditions.levelFingerprint.hasPrefix(entryFingerprint + ":") { return true }
            guard let mobileFingerprint, conditions.levelFingerprint == mobileFingerprint else { return false }
            // The fingerprint itself binds the current member path, even after reordering.
            return Int(conditions.levelID).map { $0 >= 0 } == true
        }
    }

    public static func sequelAddresses(for pack: SequelFanPack, gameData: URL?) -> [Sequel] {
        let fingerprint = gameData.flatMap { try? MobileContentFingerprint.digest(directory: $0) }
        return sequelAddresses(for: pack, contentFingerprint: fingerprint)
    }

    static func sequelAddresses(for pack: SequelFanPack, contentFingerprint: String?) -> [Sequel] {
        pack.levels.enumerated().map { index, entry in
            let mobile = contentFingerprint.map {
                MobileContentFingerprint.levelFingerprint(content: $0,
                    level: pack.id + "\0" + entry.path + "\0" + entry.fingerprint)
            }
            return Sequel(engine: pack.engine, packID: pack.id, path: entry.path, entryFingerprint: entry.fingerprint,
                          index: index, mobileFingerprint: mobile)
        }
    }
}
