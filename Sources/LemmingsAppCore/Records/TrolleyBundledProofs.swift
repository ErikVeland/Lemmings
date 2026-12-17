import Foundation
import CryptoKit
import NxlvKit

public struct TrolleyBundledProofs: Sendable {
    public let catalogue: TrolleyProofCatalogue
    public let engineFingerprint: String
    let targets: [TrolleyConditions: TrolleyMaximum]

    public static func load(storage: AppStorage = .current()) -> Self? {
        load(from: storage.resources.appendingPathComponent("Trolley"))
    }
    public static func load(from root: URL) -> Self? {
        guard let bytes = try? Data(contentsOf: root.appendingPathComponent("verified-maxima.json")),
              let fingerprint = try? String(contentsOf: root.appendingPathComponent("engine-fingerprint.txt"), encoding: .utf8) else { return nil }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        guard let catalogue = try? decoder.decode(TrolleyProofCatalogue.self, from: bytes),
              catalogue.engineSourceFingerprint == fingerprint.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        for entry in catalogue.levels {
            guard let witness = entry.witness, witness.path.hasPrefix("witnesses/"),
                  !witness.path.split(separator: "/").contains(".."),
                  let replay = try? Data(contentsOf: root.appendingPathComponent(witness.path)),
                  SHA256.hash(data: replay).map({ String(format: "%02x", $0) }).joined() == witness.sha256 else { return nil }
        }
        let engine = catalogue.engineSourceFingerprint
        let published = Set(catalogue.levels.compactMap(\.conditions))
        var targets: [TrolleyConditions: TrolleyMaximum] = [:]
        for conditions in published {
            guard let proof = catalogue.rescueTarget(for: conditions, engineFingerprint: engine) else { continue }
            targets[conditions] = proof
            if let live = campaignConditions(for: conditions), !published.contains(live) {
                targets[live] = proof
            }
        }
        return Self(catalogue: catalogue, engineFingerprint: engine, targets: targets)
    }

    // The Mac records an empty practice list in campaign saves. Keep both comparison IDs.
    private static func campaignConditions(for c: TrolleyConditions) -> TrolleyConditions? {
        guard c.gameID == "lemmings2", c.packID == "tribes", c.rulesetVersion == "l2-native-v1",
              c.physicsMode == "l2-native-v1", c.modifiers["practice"] == "false",
              c.modifiers["practiceSkills"] == nil else { return nil }
        var modifiers = c.modifiers
        modifiers["practiceSkills"] = ""
        return TrolleyConditions(gameID: c.gameID, packID: c.packID, levelID: c.levelID,
            levelFingerprint: c.levelFingerprint, rulesetVersion: c.rulesetVersion,
            physicsMode: c.physicsMode, population: c.population, rescueRequirement: c.rescueRequirement,
            startingSkills: c.startingSkills, timeLimitSeconds: c.timeLimitSeconds,
            modifiers: modifiers, rewindPolicy: c.rewindPolicy)
    }

    public func maximum(for conditions: TrolleyConditions) -> TrolleyMaximum? {
        targets[conditions]
    }
    public var maxima: [String: TrolleyMaximum] {
        var result: [String: TrolleyMaximum] = [:]
        for (conditions, proof) in targets {
            for assisted in [false, true] { result[conditions.comparisonID(assisted: assisted)] = proof }
        }
        return result
    }
}
