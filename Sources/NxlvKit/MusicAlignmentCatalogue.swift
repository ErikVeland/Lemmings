import Foundation

/// Matching passages measured against the original audio for two versions of a composition.
public struct MusicAlignmentCatalogue: Sendable {
    public static let tempoRatios = 0.64...1.56

    public struct Passage: Decodable, Sendable {
        public let firstStart: Double
        public let secondStart: Double
        public let firstEnd: Double
        public let secondEnd: Double
        let similarity: Double

        public var rate: Double { (secondEnd - secondStart) / (firstEnd - firstStart) }

        public func position(matching seconds: Double) -> Double? {
            guard (firstStart...firstEnd).contains(seconds) else { return nil }
            return secondStart + (seconds - firstStart) * rate
        }

        public init(from decoder: any Decoder) throws {
            var values = try decoder.unkeyedContainer()
            firstStart = try values.decode(Double.self)
            secondStart = try values.decode(Double.self)
            firstEnd = try values.decode(Double.self)
            secondEnd = try values.decode(Double.self)
            similarity = try values.decode(Double.self)
            guard values.isAtEnd, [firstStart, secondStart, firstEnd, secondEnd, similarity].allSatisfy(\.isFinite),
                  firstStart >= 0, secondStart >= 0, firstEnd > firstStart, secondEnd > secondStart,
                  MusicAlignmentCatalogue.tempoRatios.contains(rate), (0...1).contains(similarity)
            else { throw Invalid.invalid }
        }

        fileprivate init(reversing other: Self) {
            firstStart = other.secondStart
            secondStart = other.firstStart
            firstEnd = other.secondEnd
            secondEnd = other.firstEnd
            similarity = other.similarity
        }
    }

    public struct Match: Sendable {
        public let passage: Passage
        public let sourcePosition: Double
    }

    private struct Pair: Decodable {
        let first: String
        let second: String
        let semitones: Int?
        let sections: [Passage]
    }

    private struct Payload: Decodable {
        let schemaVersion: Int
        let sources: [String: String]
        let pairs: [Pair]
    }

    private enum Invalid: Error { case invalid }
    private let sources: [String: String]
    private let pairs: [String: [String: [Passage]]]

    public init(data: Data) throws {
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        guard payload.schemaVersion == 1, payload.sources.values.allSatisfy({ $0.count == 64 && $0.allSatisfy(\.isHexDigit) })
        else { throw Invalid.invalid }
        var pairs: [String: [String: [Passage]]] = [:]
        for pair in payload.pairs {
            guard pair.first != pair.second, payload.sources[pair.first] != nil, payload.sources[pair.second] != nil,
                  pairs[pair.first]?[pair.second] == nil, !pair.sections.isEmpty,
                  (-6...6).contains(pair.semitones ?? 0) else { throw Invalid.invalid }
            let ordered = pair.sections.sorted { $0.similarity > $1.similarity }
            pairs[pair.first, default: [:]][pair.second] = ordered
            pairs[pair.second, default: [:]][pair.first] = ordered.map(Passage.init(reversing:))
        }
        self.pairs = pairs
        self.sources = payload.sources
    }

    public static func load(at root: URL) -> Self? {
        guard let data = try? Data(contentsOf: root.appendingPathComponent("alignment.json")) else { return nil }
        return try? Self(data: data)
    }

    /// Require enough corresponding audio to finish the fade before either passage ends.
    public func match(from outgoing: MusicTimingCatalogue.Entry, to incoming: MusicTimingCatalogue.Entry,
                      at position: Double, outgoingRate: Double, incomingNativeRate: Double,
                      duration: Double, maximumWait: Double = 0) -> Match? {
        guard position.isFinite, outgoingRate.isFinite, outgoingRate > 0, incomingNativeRate.isFinite,
              incomingNativeRate > 0, duration.isFinite, duration > 0, maximumWait.isFinite, maximumWait >= 0,
              sources[outgoing.variantID] == outgoing.sourceSHA256,
              sources[incoming.variantID] == incoming.sourceSHA256,
              let passages = pairs[outgoing.variantID]?[incoming.variantID] else { return nil }
        var upcoming: Match?
        for passage in passages {
            let startRatio = passage.rate * outgoingRate / incomingNativeRate
            let outgoingEndRate = incomingNativeRate / passage.rate
            let sourceDuration = duration * max(outgoingRate, outgoingEndRate)
            let start = max(position, passage.firstStart)
            guard Self.tempoRatios.contains(startRatio), Self.tempoRatios.contains(1 / passage.rate),
                  start + sourceDuration <= passage.firstEnd, passage.firstEnd <= outgoing.durationSeconds,
                  passage.secondEnd <= incoming.durationSeconds else { continue }
            let match = Match(passage: passage, sourcePosition: start)
            if start == position { return match }
            if start - position <= maximumWait * outgoingRate && start < (upcoming?.sourcePosition ?? .infinity) {
                upcoming = match
            }
        }
        return upcoming
    }
}
