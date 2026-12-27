import Foundation
import NxlvKit

// Verify actual locally owned native expansion fixtures. Source topics explicitly
// cover all release-specific speed trials (1033) and invariant terrain cells
// on DOS ONML (1494). Never import historical records or expanded stock.
let args = CommandLine.arguments
guard args.count == 3 else { fatalError("Provide authorised Ports root and ClassicFamilyCompletion fixture root") }
let ports = URL(fileURLWithPath: args[1], isDirectory: true)
let fixtures = URL(fileURLWithPath: args[2], isDirectory: true)
let editions: [(ClassicTitle, String, String)] = [
    (.ohNoMoreLemmings, "oh_no_more_lemmings_dos-1991-11-14_2232", "classic-dos-onml"),
    (.xmasLemmings1991, "xmas_dos_XmasLemmingsV1.9", "classic-dos-xmas-1991"),
    (.xmasLemmings1992, "xmas_dos_XmasLemmingsV1.9a1", "classic-dos-xmas-1992"),
    (.holidayLemmings1993, "holiday_native_1993", "classic-native-mac-holiday-1993"),
    (.holidayLemmings1994, "holiday_native_1994", "classic-native-mac-holiday-1994"),
]
// Published non-glitch terrain-preserving cases only; local witness must prove
// them independently, and a failure is not evidence of impossibility.
let undamaged: [String: Set<Int>] = [
    "Tame": [2,4,7,8,9,13,14,15],
    "Crazy": [4,5,11],
    "Wild": [3,8,11,16,19,20],
    "Wicked": [4,9,13,15,17,18,20],
    "Havoc": [10,12,16,17]
]
var results: [ClassicForumChallengeEntry] = []
for (title, folder, engine) in editions {
    let root = ports.appendingPathComponent(folder)
    do {
        let set = try ClassicDataSet.detect(directory: root)
        guard set.title == title else { throw ClassicForumChallengeVerificationError.wrongLevel }
        let assets = try ClassicMainDATAssets.load(from: root)
        var grounds: [Int:ClassicGroundSet] = [:]
        var specials: [Int:ClassicSpecialGraphic] = [:]
        for item in set.campaign.levels {
            do {
                let level = item.level
                let ground: ClassicGroundSet
                if let existing = grounds[level.groundStyle] { ground = existing }
                else {
                    ground = try ClassicGroundSet.load(style: level.groundStyle, from: root)
                    grounds[level.groundStyle] = ground
                }
                var special: ClassicSpecialGraphic?
                if level.specialStyle > 0 {
                    if let existing = specials[level.specialStyle] { special = existing }
                    else {
                        let loaded = try ClassicSpecialGraphic.load(index: level.specialStyle - 1, from: root)
                        specials[level.specialStyle] = loaded; special = loaded
                    }
                }
                let rendered = try ClassicLevelRenderer.render(level, groundSet: ground, specialGraphic: special)
                let base = try ClassicDOSSimulation(level: level, renderedLevel: rendered, mainDATAssets: assets,
                    mechanics: ClassicDOSMechanics(title: title, rank: item.rank))
                let fixture = fixtures.appendingPathComponent(title.rawValue).appendingPathComponent(String(format: "%@-%02d.json", item.rank.lowercased(), item.number))
                let replay = try JSONDecoder().decode(ClassicDOSReplay.self, from: Data(contentsOf: fixture))
                guard replay.rank == item.rank, replay.number == item.number, replay.sourceRules == nil,
                    replay.initialStateHash == ClassicDOSReplayRecorder.stateHash(of: base),
                    replay.initialLevelFingerprint == nil || replay.initialLevelFingerprint == base.levelSourceFingerprint
                else { throw ClassicForumChallengeVerificationError.wrongLevel }
                let baseline = try ClassicDOSReplayPlayer.run(replay, simulation: base, verify: true)
                guard baseline.didWin else { throw ClassicForumChallengeVerificationError.incomplete }
                var proposals: [(String,Int,ClassicForumChallengeRules)] = [("speed",1033,.init(maxTicks: baseline.ticks))]
                if title == .ohNoMoreLemmings, undamaged[item.rank]?.contains(item.number) == true {
                    proposals.append(("undamaged",1494,.init(terrainRule: .preserveOriginal)))
                }
                for (family, topic, rule) in proposals {
                    do {
                        let witness = try ClassicForumChallengeVerifier.certify(base: base, expectedLevelFingerprint: base.levelSourceFingerprint,
                            rules: rule, events: replay.events)
                        results.append(.init(rank: item.rank, number: item.number, title: level.title, family: family,
                            source: "https://www.lemmingsforums.net/index.php?topic=\(topic).0", engine: engine,
                            levelFingerprint: witness.levelFingerprint, rules: rule, rulesFingerprint: witness.rulesFingerprint,
                            provenSaved: witness.saved, provenTicks: witness.ticks, finalStateHash: witness.finalStateHash))
                        print("CERTIFIED \(engine) \(item.rank) \(item.number) \(family) saved \(witness.saved) ticks \(witness.ticks)")
                    } catch { print("UNQUALIFIED \(engine) \(item.rank) \(item.number) \(family): \(error)") }
                }
            } catch { print("UNQUALIFIED \(engine) \(item.rank) \(item.number) base: \(error)") }
        }
    } catch { print("UNAVAILABLE \(engine) \(error)") }
}
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys,.prettyPrinted]
print("CATALOGUE_BEGIN")
print(String(decoding: try encoder.encode(results), as: UTF8.self))
print("CATALOGUE_END")
print("CERTIFIED_COUNT \(results.count)")
