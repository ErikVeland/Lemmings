import Foundation

public struct MobileDioramaActor: Equatable, Sendable {
    public let id: Int
    public let foot: MobilePoint
    public let direction: Int
    public let action: String
    public let animationFrame: Int
    public let fallDistance: Int
}

public struct MobileDioramaProp: Equatable, Sendable {
    public enum Kind: String, Sendable { case hatch, exit, water, fire, trap, pickup, oneWayLeft, oneWayRight }
    public let kind: Kind
    public let bounds: MobileRect

    init(_ kind: Kind, x: Int, y: Int, width: Int, height: Int) {
        self.kind = kind
        bounds = .init(x: Double(x), y: Double(y), width: Double(width), height: Double(height))
    }
}

public struct MobileDioramaTerrain: Sendable {
    public let width: Int
    public let height: Int
    public let solid: [UInt8]
    public let initialSolid: [UInt8]
    public let steel: [UInt8]
    public let style: Int?
    public let artwork: [UInt8]

    init(width: Int, height: Int, solid: [UInt8], initialSolid: [UInt8],
         steel: [UInt8] = [], style: Int? = nil, artwork: [UInt8] = []) {
        self.width = width
        self.height = height
        self.solid = solid
        self.initialSolid = initialSolid
        self.steel = steel
        self.style = style
        self.artwork = artwork
    }
}
