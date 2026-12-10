import Foundation
import LemmingsAppCore
import NxlvKit

public struct MobileLevelRecord: Sendable {
    private enum Metadata: Sendable {
        case native(TrolleyConditions, selectedPack: Bool)
        case classic(index: Int, conditions: TrolleyConditions)
        case unranked(id: String, rules: String, total: Int, required: Int)
    }

    public let levelIdentifier: String
    public let engineIdentifier: String
    private let title: String
    private let metadata: Metadata

    public init(session: any MobileGameSession, summary: MobileLevelSummary) {
        let identifier = session.levelIdentifier
        levelIdentifier = identifier
        engineIdentifier = session.engineIdentifier
        title = summary.title
        let fanParts = identifier.split(separator: "/")
        let sequelFan = fanParts.count == 4 && fanParts[0] == "sequel-fan"
        let fanPack = sequelFan ? String(fanParts[1]) : nil
        let fanLevel = sequelFan ? String(fanParts[2]) : nil
        if let tribes = session as? Lemmings2MobileSession {
            let c = tribes.initialRuntime.configuration
            let skills = Dictionary(zip(c.skills, c.supplies).map {
                (TrolleyCapture.skillKey($0.0.name), $0.1)
            }, uniquingKeysWith: +)
            let levelID = c.isPractice ? "practice-\(session.levelIndex)" : "\(session.levelIndex / 10):\(session.levelIndex % 10)"
            let conditions = TrolleyConditions(gameID: "lemmings2", packID: fanPack ?? "tribes", levelID: fanLevel ?? levelID,
                levelFingerprint: session.levelFingerprint, rulesetVersion: session.engineFingerprint,
                physicsMode: session.engineFingerprint, population: c.total, rescueRequirement: 1,
                startingSkills: skills, timeLimitSeconds: Double(c.timeLimit),
                modifiers: ["practice": String(c.isPractice), "releaseInterval": String(c.releaseInterval),
                    "firstReleaseTick": String(c.firstReleaseTick),
                    "practiceSkills": c.isPractice ? c.skills.map { String($0.rawValue) }.joined(separator: ",") : ""])
            metadata = .native(conditions, selectedPack: false)
            return
        }
        if let chronicles = session as? Lemmings3MobileSession {
            let c = chronicles.initialRuntime.configuration
            let number = (session.levelIndex / 30) * 100 + 1 + session.levelIndex % 30
            let conditions = TrolleyConditions(gameID: "lemmings3", packID: fanPack ?? "chronicles", levelID: fanLevel ?? String(number),
                levelFingerprint: session.levelFingerprint, rulesetVersion: session.engineFingerprint,
                physicsMode: session.engineFingerprint, population: c.total + c.extras.count, rescueRequirement: 1,
                startingSkills: [:], timeLimitSeconds: Double(c.timeLimit),
                modifiers: ["releaseInterval": String(c.releaseInterval), "releaseDelay": String(c.releaseDelay),
                    "reserves": String(c.total), "extras": String(c.extras.count)])
            metadata = .native(conditions, selectedPack: false)
            return
        }
        if let initial = session.actionReplayInitial, case let .neolemmix(game) = initial {
            let c = game.configuration
            let parts = identifier.split(separator: "/", maxSplits: 2).map(String.init)
            let skills = Dictionary(c.skills.map { (TrolleyCapture.skillKey($0.key.rawValue), $0.value.availableCount ?? -1) }, uniquingKeysWith: +)
            let conditions = TrolleyConditions(gameID: "neolemmix", packID: parts.count > 1 ? parts[1] : "",
                levelID: parts.count > 2 ? parts[2] : identifier,
                levelFingerprint: session.levelFingerprint, rulesetVersion: session.engineFingerprint,
                physicsMode: session.engineFingerprint, population: c.totalLemmings, rescueRequirement: c.requiredToSave,
                startingSkills: skills, timeLimitSeconds: c.timeLimitTicks.map { Double($0) / session.ticksPerSecond },
                modifiers: ["spawnInterval": String(c.spawnInterval), "spawnIntervalLocked": String(c.spawnIntervalLocked)])
            metadata = .native(conditions, selectedPack: parts.count <= 1)
            return
        }
        guard let classic = session as? ClassicMobileSession else {
            metadata = .unranked(id: session.levelFingerprint, rules: session.engineFingerprint,
                total: session.snapshot.total, required: session.snapshot.required)
            return
        }
        let initial = classic.initialSimulation
        let snapshot = session.snapshot
        let starting = Dictionary(initial.configuration.initialSkills.map {
            (TrolleyCapture.skillKey($0.key.rawValue), $0.value)
        }, uniquingKeysWith: +)
        let conditions = TrolleyConditions(gameID: "", packID: "", levelID: "",
            levelFingerprint: TrolleyCapture.classicFingerprint(initial),
            rulesetVersion: "classic-dos-v1", physicsMode: "classic-dos-v1", population: snapshot.total,
            rescueRequirement: snapshot.required, startingSkills: starting,
            timeLimitSeconds: initial.remainingTimeSeconds.map(Double.init))
        metadata = .classic(index: session.levelIndex, conditions: conditions)
    }

    public func resolved(pack: String, classicFanPackName: String? = nil,
                         canonicalClassicConditions: [TrolleyConditions] = []) -> ArcadeLevel {
        switch metadata {
        case let .native(initial, selectedPack):
            let conditions = selectedPack
                ? Self.identify(initial, gameID: initial.gameID, packID: pack, levelID: initial.levelID)
                : initial
            return .init(id: conditions.levelFingerprint, title: title, game: pack,
                rules: conditions.rulesetVersion, total: conditions.population,
                required: conditions.rescueRequirement, conditions: conditions)
        case let .classic(index, initial):
            let canonical = canonicalClassicConditions.first {
                $0.levelFingerprint == initial.levelFingerprint && $0.startingSkills == initial.startingSkills
                    && $0.population == initial.population && $0.rescueRequirement == initial.rescueRequirement
                    && $0.timeLimitSeconds == initial.timeLimitSeconds
            }
            let official = ClassicTitle.allCases.first { levelIdentifier.hasPrefix($0.rawValue + "-") }
            var gameID = official?.rawValue ?? (pack.hasPrefix("release/") ? String(pack.dropFirst(8)) : "fan")
            var packID = official == nil ? pack : String(levelIdentifier.split(separator: "/").first ?? Substring(pack))
            var levelID = official == nil ? levelIdentifier : "level-\(index)"
            if levelIdentifier.hasPrefix("fan/") {
                gameID = "fan"
                let parts = levelIdentifier.split(separator: "/", maxSplits: 3)
                if parts.count == 4 {
                    if let classicFanPackName { packID = classicFanPackName }
                    let key = String(parts[3])
                    if let divider = key.lastIndex(of: "#") {
                        let section = String(key[key.index(after: divider)...])
                        levelID = String(key[..<divider]) + ":" + (section == "-1" ? "whole-file" : section)
                    }
                }
            }
            let conditions = canonical ?? Self.identify(initial, gameID: gameID, packID: packID, levelID: levelID)
            return .init(id: conditions.gameID + ":" + conditions.levelID, title: title, game: pack,
                rules: "classic-dos-v1", total: initial.population, required: initial.rescueRequirement, conditions: conditions)
        case let .unranked(id, rules, total, required):
            return .init(id: id, title: title, game: pack, rules: rules, total: total, required: required)
        }
    }

    private static func identify(_ conditions: TrolleyConditions, gameID: String, packID: String, levelID: String) -> TrolleyConditions {
        .init(gameID: gameID, packID: packID, levelID: levelID,
            levelFingerprint: conditions.levelFingerprint, rulesetVersion: conditions.rulesetVersion,
            physicsMode: conditions.physicsMode, population: conditions.population,
            rescueRequirement: conditions.rescueRequirement, startingSkills: conditions.startingSkills,
            timeLimitSeconds: conditions.timeLimitSeconds, modifiers: conditions.modifiers, rewindPolicy: conditions.rewindPolicy)
    }
}
