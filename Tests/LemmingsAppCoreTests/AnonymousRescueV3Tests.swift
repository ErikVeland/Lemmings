import Foundation
import Testing
import NxlvKit
@testable import LemmingsAppCore

@MainActor private final class LocalRescueV3Transport:AnonymousTelemetryTransport {
    let port:Int
    private let session=URLSession(configuration:.ephemeral)
    var posts:[Data]=[]
    var outcomes:[String]=[]
    var dropFirstRescueReceipt=true
    init(port:Int){self.port=port}
    func data(for request:URLRequest)async throws->(Data,URLResponse) {
        let original=try #require(request.url)
        #expect(original.host=="counts.example.org")
        #expect(original.path.hasPrefix("/lemmings-api/"))
        var local=request
        local.url=URL(string:"http://127.0.0.1:\(port)"+String(original.path.dropFirst("/lemmings-api".count)))!
        let (bytes,response)=try await session.data(for:local)
        let http=try #require(response as? HTTPURLResponse)
        if original.path.hasSuffix("/v3/rescue-events") {
            posts.append(try #require(request.httpBody))
            let value=try #require(JSONSerialization.jsonObject(with:bytes) as? [String:Any])
            outcomes.append(value["outcome"] as? String ?? "invalid")
            if dropFirstRescueReceipt {dropFirstRescueReceipt=false;throw URLError(.timedOut)}
        }
        return (bytes,HTTPURLResponse(url:original,statusCode:http.statusCode,httpVersion:"HTTP/1.1",headerFields:nil)!)
    }
    func readBoard()async throws->CountryRescueLeaderboard {
        let (data,_)=try await data(for:URLRequest(url:URL(string:"https://counts.example.org/lemmings-api/v1/saved-by-country")!))
        return try JSONDecoder().decode(CountryRescueLeaderboard.self,from:data)
    }
}

@Suite struct AnonymousRescueV3Tests {
    @Test func queuePersistsRandomNonceAndNeverReattributes()throws {
        let storage=try AppStorage.temporary(named:"rescue-v3")
        defer{storage.removeTemporaryFiles()}
        let store=AnonymousRescueOutboxStore(storage:storage)
        let attempt=UUID()
        var state=AnonymousRescueOutbox()
        try state.capture(attempt:attempt,amount:123,country:"AU")
        try state.capture(attempt:attempt,amount:123,country:"AU")
        #expect(state.pending.count==1)
        let original=try #require(state.pending.first)
        #expect(original.nonce != attempt)
        try store.save(state)
        #expect(try store.load()==state)
        let raw=try #require(JSONSerialization.jsonObject(with:JSONEncoder().encode(original.wire)) as? [String:Any])
        #expect(Set(raw.keys)==["event","amount","country","nonce"])
        #expect(raw["nonce"] as? String==original.nonce.uuidString.lowercased())
        #expect(raw["country"] as? String=="AU")
        state.reconcileCountry("NZ")
        #expect(state.pending.first?.country==nil)
        #expect(state.pending.first?.nonce==original.nonce)
        let begun=state.begin();let noCountry=try #require(begun)
        let wire=try #require(JSONSerialization.jsonObject(with:JSONEncoder().encode(noCountry.wire)) as? [String:Any])
        #expect(wire["country"] is NSNull)
        state.retire(noCountry)
        try state.capture(attempt:UUID(),amount:9,country:"AU")
        _=state.begin();state.reconcileCountry(nil)
        #expect(state.pending.isEmpty)
        try state.capture(attempt:attempt,amount:123,country:nil)
        #expect(state.pending.isEmpty)
        #expect(throws:AnonymousRescueOutbox.Failure.self) {try state.capture(attempt:UUID(),amount:5,country:"IL")}
        try store.save(state);#expect(try store.load()==state)
        try store.clear();#expect(try store.load().pending.isEmpty)
        #expect(RescueCountry.codes.count==248);#expect(!RescueCountry.codes.contains("IL"))
    }

    @Test func legacyCountryRowsPreserveHistoricalTotalWithoutSelectableExcludedTeam()throws {
        let data=Data("""
        {"saved":275,"unattributed":25,"smallCountryRescues":0,"minimumCountryRescues":100,"countries":[{"country":"IL","saved":150},{"country":"AU","saved":100}]}
        """.utf8)
        let board=try JSONDecoder().decode(CountryRescueLeaderboard.self,from:data)
        #expect(board.valid);#expect(board.groupedSmallCountryRescues==150)
        #expect(board.ranked.count==1 && board.ranked.first?.row.country=="AU" && board.ranked.first?.rank==1)
        #expect(board.saved==275)
    }

    @Test(.enabled(if:ProcessInfo.processInfo.environment["FORUM_RESCUE_V3_TEST_PORT"] != nil))
    @MainActor func actualCollectorLostReceiptRetryRestartAndOptOut()async throws {
        let port=try #require(Int(ProcessInfo.processInfo.environment["FORUM_RESCUE_V3_TEST_PORT"] ?? ""))
        let storage=try AppStorage.temporary(named:"real-rescue-v3")
        defer{storage.removeTemporaryFiles()}
        let transport=LocalRescueV3Transport(port:port)
        let endpoint=URL(string:"https://counts.example.org/lemmings-api")!
        let telemetry=AnonymousTelemetry(storage:storage,endpoint:endpoint,transport:transport,rescueEventsV3:true,rescueRetryNanoseconds:20_000_000)
        let conditions=TrolleyConditions(gameID:"lemmings",packID:"synthetic",levelID:"level-3",levelFingerprint:"fixture",rulesetVersion:"fixture",physicsMode:"fixture",population:200,rescueRequirement:1,startingSkills:[:],timeLimitSeconds:nil)
        let level=ArcadeLevel(id:"test",title:"Synthetic",game:"Synthetic",rules:"fixture",total:200,required:1,conditions:conditions)
        #expect(telemetry.rescueCountry==nil && transport.posts.isEmpty)
        telemetry.decideInitialSharing(true,country:"AU")
        let attempt=UUID()
        telemetry.finish(level,hotSeat:false,attemptID:attempt,won:true,saved:123)
        for _ in 0..<500 where telemetry.pendingRescueEvents>0 {try await Task.sleep(nanoseconds:10_000_000)}
        #expect(telemetry.pendingRescueEvents==0)
        #expect(transport.posts.count==2)
        #expect(transport.posts.first==transport.posts.last)
        #expect(transport.outcomes==["accepted","unchanged"])
        #expect(telemetry.localSavedTotal==123)
        telemetry.finish(level,hotSeat:false,attemptID:attempt,won:true,saved:123)
        #expect(transport.posts.count==2)
        let first=try await transport.readBoard()
        #expect(first.saved==123 && first.ranked.first?.row.country=="AU" && first.ranked.first?.row.saved==123)
        #expect(telemetry.setRescueCountry(nil))
        telemetry.finish(level,hotSeat:false,attemptID:UUID(),won:true,saved:25)
        for _ in 0..<500 where telemetry.pendingRescueEvents>0 {try await Task.sleep(nanoseconds:10_000_000)}
        #expect(telemetry.pendingRescueEvents==0)
        let second=try await transport.readBoard()
        #expect(second.saved==148 && second.unattributed==25)
        // Stage an already attempted entry as if the app died after the
        // collector accepted but before the local acknowledgement persisted.
        let store=AnonymousRescueOutboxStore(storage:storage)
        var queue=try store.load();try queue.capture(attempt:UUID(),amount:12,country:nil)
        let begun=queue.begin();let inFlight=try #require(begun);try store.save(queue)
        var packet=URLRequest(url:endpoint.appendingPathComponent("v3/rescue-events"));packet.httpMethod="POST"
        packet.httpBody=try JSONEncoder().encode(inFlight.wire);packet.setValue("application/json",forHTTPHeaderField:"Content-Type")
        _=try await transport.data(for:packet)
        let restarted=AnonymousTelemetry(storage:storage,endpoint:endpoint,transport:transport,rescueEventsV3:true,rescueRetryNanoseconds:20_000_000)
        for _ in 0..<500 where restarted.pendingRescueEvents>0 {try await Task.sleep(nanoseconds:10_000_000)}
        #expect(restarted.pendingRescueEvents==0)
        #expect(transport.outcomes.suffix(2)==["accepted","unchanged"])
        let afterRestart=try await transport.readBoard()
        #expect(afterRestart.saved==160 && afterRestart.unattributed==37)
        restarted.setSharing(false)
        restarted.finish(level,hotSeat:false,attemptID:UUID(),won:true,saved:50)
        #expect(restarted.pendingRescueEvents==0)
        #expect(try store.load().pending.isEmpty)
        let afterOptOut=try await transport.readBoard()
        #expect(afterOptOut.saved==160 && afterOptOut.unattributed==37)
        #expect(restarted.rescueCountry==nil)
    }
}
