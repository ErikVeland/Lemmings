import Foundation
import Testing

@testable import NxlvKit

struct Lemmings3ForumChallengeTests {
  @Test(
    .enabled(
      if: ProcessInfo.processInfo.environment["FORUM_L3_ROOT"] != nil
        && ProcessInfo.processInfo.environment["FORUM_L3_FIXTURES"] != nil))
  @MainActor func authenticToolStartAndReserveSeparation() throws {
    let root = URL(
      fileURLWithPath: try #require(ProcessInfo.processInfo.environment["FORUM_L3_ROOT"]))
    let fixtures = URL(
      fileURLWithPath: try #require(ProcessInfo.processInfo.environment["FORUM_L3_FIXTURES"]))
    let source = try Lemmings3ForumSource(root: root, number: 2)
    let witness = try JSONDecoder().decode(
      Lemmings3ForumWitness.self,
      from: Data(contentsOf: fixtures.appendingPathComponent("002.json")))
    let rules = Lemmings3ForumRules(
      metric: .toolStarts, maxActions: 3, maxToolStarts: 3, minimumSaved: 12, minimumSurvivors: 22)
    let entry = try Lemmings3ForumSession.certify(source: source, rules: rules, witness: witness)
    #expect(entry.origin == "app-native-chronicles-adaptation")
    #expect(entry.accepts(source))
    #expect(entry.proven.saved == 12)
    #expect(entry.proven.reserves == 10)
    #expect(entry.proven.survivors == 22)
    #expect(entry.proven.toolStarts == 3)
    #expect(entry.proven.totalActions == 3)
    let first = try #require(witness.inputs.first)
    var run = try Lemmings3ForumSession.restoring(
      .init(eventID: "chronicles-day", tick: first.tick, inputs: []), source: source, rules: rules,
      eventID: "chronicles-day")
    #expect(run.score.toolStarts == 0)
    let accepted = run.apply(first)
    #expect(accepted)
    #expect(run.score.toolStarts == 1)
    let partial = run.checkpoint
    let resumed = try Lemmings3ForumSession.restoring(
      partial, source: source, rules: rules, eventID: run.eventID)
    #expect(resumed.score == run.score)
    #expect(Lemmings3ForumState.stateHash(resumed.game) == Lemmings3ForumState.stateHash(run.game))
    #expect(throws: Lemmings3ForumError.invalidInput) {
      try Lemmings3ForumSession.restoring(
        partial, source: source, rules: rules, eventID: "another-day")
    }
    let noTools = Lemmings3ForumRules(metric: .toolStarts, maxToolStarts: 0)
    var prohibited = try Lemmings3ForumSession.restoring(
      .init(eventID: "zero", tick: first.tick, inputs: []), source: source, rules: noTools,
      eventID: "zero")
    let refused = prohibited.apply(first)
    #expect(!refused)
    #expect(prohibited.score.toolStarts == 0)
    #expect(source.pristine.tick == 0)
    let other = try Lemmings3ForumSource(root: root, number: 3)
    #expect(!entry.accepts(other))
    let event = try Lemmings3ForumEvent(
      edition: "chronicles-test", utcDay: 20814, entry: entry, source: source)
    let another = try Lemmings3ForumEvent(
      edition: "chronicles-test", utcDay: 20815, entry: entry, source: source)
    let final = try Lemmings3ForumSession.restoring(
      .init(eventID: event.leaderboardID, tick: witness.expected.ticks, inputs: witness.inputs),
      source: source, rules: rules, eventID: event.leaderboardID)
    var ledger = Lemmings3ForumLedger()
    let record = try ledger.record(final, event: event)
    #expect(record.finalStateHash == entry.finalStateHash)
    #expect(ledger.personalBest(for: another) == nil)
    #expect(try ledger.submission(event: event, source: source) == nil)
    ledger.setOptIn(true, event: event)
    let request = try #require(try ledger.submission(event: event, source: source))
    let verified = try Lemmings3ForumLeaderboardVerifier.verify(
      request, event: event, source: source)
    #expect(verified.score == entry.proven)
    #expect(throws: Lemmings3ForumError.wrongEvent) {
      try Lemmings3ForumLeaderboardVerifier.verify(request, event: another, source: source)
    }
    var board = Lemmings3ForumStandings(event: event)
    try board.accept(verified)
    let second = Lemmings3ForumSubmission(
      eventID: event.leaderboardID, participantToken: UUID().uuidString.lowercased(),
      finalTick: request.finalTick, inputs: request.inputs)
    try board.accept(Lemmings3ForumLeaderboardVerifier.verify(second, event: event, source: source))
    #expect(board.rows.map(\.rank) == [1, 1])
    ledger.setOptIn(false, event: event)
    #expect(ledger.revocationTokens(for: event) == [request.participantToken])
    #expect(try ledger.submission(event: event, source: source) == nil)
  }
}
