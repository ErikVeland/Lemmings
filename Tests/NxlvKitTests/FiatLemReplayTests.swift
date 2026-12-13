import CryptoKit
import Foundation
import NxlvKit
import Testing

@Suite("Fiat Lem! source replays")
struct FiatLemReplayTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LEMMINGS_FIAT_REPLAYS"] != nil),
          arguments: ["Incipio", "Proficio", "Scando", "Impero"])
    func verifyRank(_ rank: String) throws {
        let environment = ProcessInfo.processInfo.environment
        let root = URL(fileURLWithPath: try #require(environment["LEMMINGS_FIAT_FULL_RESOURCES"]))
            .appendingPathComponent("NeoLemmix")
        let folder = URL(fileURLWithPath: try #require(environment["LEMMINGS_FIAT_REPLAYS"]))
        let manifest = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Documentation/ReleaseReadiness/FiatLem-verification.tsv")
        let rows = try String(contentsOf: manifest, encoding: .utf8).split(separator: "\n")
            .filter { $0.hasPrefix(rank + "/") }
        try #require(rows.count == 20)
        let pack = try #require(NeoLemmixPackLibrary.discover(in: root.appendingPathComponent("levels/Fiat Lem!")).first)
        let resolver = NxlvStyleResolver(stylesRootURL: root.appendingPathComponent("styles"))
        var files: [String: URL] = [:]
        for url in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            where url.pathExtension.lowercased() == "nxrp" {
            let hash = SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
            files[hash] = url
        }

        var checked = Set<String>()
        for row in rows {
            let fields = row.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            try #require(fields.count == 13)
            let path = fields[0]
            try #require(checked.insert(path).inserted, "Duplicate level \(path)")
            let source = try #require(pack.levels.first { $0.relativePath == path }, "\(path)")
            try #require(source.sourceRevision == fields[3], "\(path)")
            let file = try #require(files[fields[5]], "Missing replay for \(path)")
            let decoded = NxrpReplayDecoder.decode(try String(contentsOf: file, encoding: .utf8))
            try #require(!decoded.hasErrors)
            let replay = try #require(decoded.replay)
            let level = try #require(NxlvLevel(text: String(contentsOf: source.url, encoding: .utf8)))
            #expect(source.levelID == fields[2])
            #expect(String(level.version ?? 0) == fields[4])
            #expect(String(replay.metadata.levelVersion ?? 0) == fields[6])
            let resolution = resolver.resolve(level: level)
            try #require(resolution.isComplete, "\(path)")
            let result = NxlvRenderer().render(level: level, resolution: resolution)
            try #require(!result.hasErrors, "\(path)")
            let rendered = try #require(result.renderedLevel)
            var playback = try NxrpReplayPlayback(sourceCompatibleReplay: replay, level: level, renderedLevel: rendered)
            let rescued = try playback.runToSourceCutoff()
            try #require(rescued, "\(path)")
            var simulation = playback.simulation
            if !simulation.isComplete {
                simulation.enqueue(.nuke, atTick: simulation.tickCount + 1)
                let limit = simulation.tickCount + 5_000
                while !simulation.isComplete && simulation.tickCount < limit { simulation.tick() }
            }
            #expect(simulation.didWin, "\(path)")
            #expect(playback.simulation.savedCount == Int(fields[7]), "\(path)")
            #expect(playback.observedCompletionFrame == Int(fields[9]), "\(path)")
            #expect(playback.simulation.configuration.requiredToSave == Int(fields[8]), "\(path)")
            #expect(replay.metadata.expectedCompletionFrame == Int(fields[11]), "\(path)")
            #expect(playback.sourceAssignmentRejections.isEmpty, "\(path)")
            let differences = playback.sourceStateDivergences
            #expect(differences.allSatisfy { $0.expectedDirection == $0.actualDirection }, "\(path)")
            let baseline = try #require(Int(fields[12]))
            #expect(differences.count <= baseline, "\(path)")
            if fields[4] == fields[6] {
                try replay.verifyLevelIdentity(level)
                if let frame = replay.metadata.expectedCompletionFrame {
                    #expect(playback.observedCompletionFrame == frame, "\(path)")
                }
            }
        }
    }
}
