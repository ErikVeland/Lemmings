public struct Lemmings2VaultRelease: Equatable, Sendable {
    public let tick: Int
    public let lemmingID: Int
    public let vaultFrame: Int
    public let velocityX: Int
    public let velocityY: Int

    static func record(_ release: Self, in history: inout [Self]?) {
        if history == nil { history = [] }
        history?.append(release)
    }

    static func prune(_ history: inout [Self]?, at tick: Int) {
        let oldest = tick - 7
        guard let first = history?.first, first.tick < oldest else { return }
        history?.removeAll { $0.tick < oldest }
        if history?.isEmpty == true { history = nil }
    }
}
