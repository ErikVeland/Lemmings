import CryptoKit
import Foundation
import NxlvKit
import Testing

@Suite("Fiat Lem! source replays")
struct FiatLemReplayTests {
    let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    func replayIndex(in directories: [URL]) throws -> [String: URL] {
        var files: [String: URL] = [:]
        for directory in directories {
            for url in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                where url.pathExtension.lowercased() == "nxrp" {
                let hash = SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
                files[hash] = url
            }
        }
        return files
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LEMMINGS_FIAT_FULL_RESOURCES"] != nil),
          arguments: ["Scando-07", "Impero-07", "Impero-12", "Impero-18"])
    func currentRevision(_ name: String) throws {
        let directory = try #require(ProcessInfo.processInfo.environment["LEMMINGS_FIAT_FULL_RESOURCES"])
        let root = URL(fileURLWithPath: directory).appendingPathComponent("NeoLemmix")
        let pack = try #require(NeoLemmixPackLibrary.discover(in: root.appendingPathComponent("levels/Fiat Lem!")).first)
        let prefix = name.replacingOccurrences(of: "-", with: "/") + " - "
        let source = try #require(pack.levels.first { $0.relativePath.hasPrefix(prefix) })
        let level = try #require(NxlvLevel(text: String(contentsOf: source.url, encoding: .utf8)))
        let resolver = NxlvStyleResolver(stylesRootURL: root.appendingPathComponent("styles"))
        let resolution = resolver.resolve(level: level)
        try #require(resolution.isComplete)
        let result = NxlvRenderer().render(level: level, resolution: resolution)
        try #require(!result.hasErrors)
        let rendered = try #require(result.renderedLevel)
        let file = repository.appendingPathComponent("Tests/Fixtures/FiatLem/\(name).nxrp")
        let decoded = NxrpReplayDecoder.decode(try String(contentsOf: file, encoding: .utf8))
        try #require(!decoded.hasErrors)
        let replay = try #require(decoded.replay)
        var playback = try NxrpReplayPlayback(replay: replay, level: level, renderedLevel: rendered)
        if name == "Scando-07" {
            let terrain = playback.simulation.terrain
            for (x, y) in [(108, 132), (172, 142)] {
                #expect(terrain.isSolid(x: x, y: y))
                #expect(!terrain.isSolid(x: x, y: y - 1))
            }
        } else if name == "Impero-12" {
            #expect(playback.simulation.configuration.entrances.first?.position == NeoLemmixPoint(x: 431, y: 27))
        }
        try playback.runToExpectedFrame()
        #expect(playback.observedCompletionFrame == replay.metadata.expectedCompletionFrame)
        #expect(playback.simulation.savedCount == playback.simulation.configuration.requiredToSave)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LEMMINGS_FIAT_REPLAYS"] != nil),
          arguments: ["Incipio", "Proficio", "Scando", "Impero"])
    func verifyRank(_ rank: String) throws {
        let environment = ProcessInfo.processInfo.environment
        let root = URL(fileURLWithPath: try #require(environment["LEMMINGS_FIAT_FULL_RESOURCES"]))
            .appendingPathComponent("NeoLemmix")
        let folder = URL(fileURLWithPath: try #require(environment["LEMMINGS_FIAT_REPLAYS"]))
        let manifest = repository
            .appendingPathComponent("Documentation/ReleaseReadiness/FiatLem-verification.tsv")
        let rows = try String(contentsOf: manifest, encoding: .utf8).split(separator: "\n")
            .filter { $0.hasPrefix(rank + "/") }
        try #require(rows.count == 20)
        let pack = try #require(NeoLemmixPackLibrary.discover(in: root.appendingPathComponent("levels/Fiat Lem!")).first)
        let resolver = NxlvStyleResolver(stylesRootURL: root.appendingPathComponent("styles"))
        let files = try replayIndex(in: [folder])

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
            #expect(differences.count == baseline, "\(path)")
            // Check each stale repair field against the original pinned replay.
            for (index, difference) in differences.enumerated() {
                #expect(difference.sequence == UInt64(index))
                let dx = difference.actualPosition.x - difference.expectedPosition.x
                let dy = difference.actualPosition.y - difference.expectedPosition.y
                switch source.levelID {
                case "x9FE286FB9FE286FB": #expect(dx == 0 && dy == -2)
                case "x13F9ACC028A674A1": #expect(dx == 40 && dy == 0)
                default: Issue.record("Unexpected position difference in \(path)")
                }
            }
            if fields[4] == fields[6] {
                try replay.verifyLevelIdentity(level)
                if let frame = replay.metadata.expectedCompletionFrame {
                    #expect(playback.observedCompletionFrame == frame, "\(path)")
                }
            }
        }
    }
}
