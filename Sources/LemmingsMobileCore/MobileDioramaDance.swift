import NxlvKit

public struct MobileDioramaDance: Equatable, Sendable {
    public enum Role: Sendable { case leader, follower }

    public struct Partner: Equatable, Sendable {
        public let id: Int
        public let foot: MobilePoint
    }

    public struct Timing: Equatable, Sendable {
        public let leader: Int
        public let follower: Int

        public init(leader: Int, follower: Int) {
            self.leader = max(1, leader)
            self.follower = max(1, follower)
        }

        private static let originalPeriods = [
            Self(leader: 14, follower: 70), Self(leader: 8, follower: 16), Self(leader: 8, follower: 16),
            Self(leader: 8, follower: 32), Self(leader: 8, follower: 16), Self(leader: 16, follower: 16),
            Self(leader: 8, follower: 24), Self(leader: 16, follower: 16), Self(leader: 16, follower: 16),
            Self(leader: 8, follower: 16), Self(leader: 16, follower: 16), Self(leader: 8, follower: 16)
        ]

        static func original(for tribe: Int) -> Self {
            originalPeriods.indices.contains(tribe) ? originalPeriods[tribe] : originalPeriods[0]
        }
    }

    public let tribe: Int
    public let role: Role
    public let age: Int
    public let period: Int
    public let partner: Partner?
    public var frame: Int { age % period }

    static func tribes(_ actor: Lemmings2Runtime.Lemming, in runtime: Lemmings2Runtime, timing: Timing) -> Self? {
        switch actor.state {
        case .attracting:
            .init(tribe: runtime.configuration.tribe, role: .leader, age: actor.age, period: timing.leader, partner: nil)
        case .dancing:
            .init(tribe: runtime.configuration.tribe, role: .follower, age: actor.age, period: timing.follower,
                  partner: runtime.attractor(for: actor).map {
                      .init(id: $0.id, foot: .init(x: Double($0.x), y: Double($0.y)))
                  })
        default: nil
        }
    }
}
