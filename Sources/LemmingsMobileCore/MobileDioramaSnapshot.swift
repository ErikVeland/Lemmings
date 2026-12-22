import Foundation
import NxlvKit

public struct MobileDioramaActor: Equatable, Sendable {
    public let id: Int
    public let foot: MobilePoint
    public let direction: Int
    public let action: String
    public let animationFrame: Int
    public let fallDistance: Int
    public let exitFrames: Int
    public let isVisible: Bool
    public let skill: MobileDioramaSkill?
    public let flight: MobileDioramaFlight?
    public let chroniclesTool: MobileDioramaChroniclesTool?
    public let watercraft: MobileDioramaWatercraft?
    public let warp: MobileDioramaWarpTransit?
    public let disarming: MobileDioramaDisarming?
    public let launch: MobileDioramaLaunch?
    public let vault: MobileDioramaVault?
    public let magnoBoots: MobileDioramaMagnoBoots?
    public let traversal: MobileDioramaTraversal?
    public let ride: MobileDioramaRide?
    public let dance: MobileDioramaDance?
    public let charge: MobileDioramaCharge?
    public let jump: MobileDioramaJump?
    public let blocker: MobileDioramaBlocker?
    public let isNeutral: Bool
    public let canopy: MobileDioramaCanopy?
    public let isZombie: Bool
    public let identityCue: NeoLemmixIdentityCue?
    /// Ordered RGB panels of the permanent-skill backpack; independent of active equipment.
    public let passivePackColours: [UInt32]
    public var isDioramaTargetable: Bool { isVisible && warp == nil && !isZombie && !isNeutral }

    init(id: Int, foot: MobilePoint, direction: Int, action: String, animationFrame: Int, fallDistance: Int,
         exitFrames: Int = 8, isVisible: Bool = true, skill: MobileDioramaSkill? = nil,
         flight: MobileDioramaFlight? = nil, chroniclesTool: MobileDioramaChroniclesTool? = nil,
         watercraft: MobileDioramaWatercraft? = nil, warp: MobileDioramaWarpTransit? = nil,
         disarming: MobileDioramaDisarming? = nil, launch: MobileDioramaLaunch? = nil,
         vault: MobileDioramaVault? = nil, magnoBoots: MobileDioramaMagnoBoots? = nil,
         traversal: MobileDioramaTraversal? = nil, ride: MobileDioramaRide? = nil, dance: MobileDioramaDance? = nil,
         charge: MobileDioramaCharge? = nil, jump: MobileDioramaJump? = nil,
         blocker: MobileDioramaBlocker? = nil, isNeutral: Bool = false, canopy: MobileDioramaCanopy? = nil,
         isZombie: Bool = false, identityCue: NeoLemmixIdentityCue? = nil, passivePackColours: [UInt32] = []) {
        self.id = id
        self.foot = foot
        self.direction = direction
        self.action = action
        self.animationFrame = animationFrame
        self.fallDistance = fallDistance
        self.exitFrames = exitFrames
        self.isVisible = isVisible
        self.skill = skill
        self.flight = flight
        self.chroniclesTool = chroniclesTool
        self.watercraft = watercraft
        self.warp = warp
        self.disarming = disarming
        self.launch = launch
        self.vault = vault
        self.magnoBoots = magnoBoots
        self.traversal = traversal
        self.ride = ride
        self.dance = dance
        self.charge = charge
        self.jump = jump
        self.blocker = blocker
        self.isNeutral = isNeutral
        self.canopy = canopy
        self.isZombie = isZombie
        self.identityCue = identityCue
        self.passivePackColours = passivePackColours
    }
}

public struct MobileDioramaProp: Equatable, Sendable {
    public enum Kind: String, Sendable { case hatch, exit, water, fire, trap, pickup, oneWayLeft, oneWayRight, button, teleporter, mechanism, utility }
    public enum Motion: Equatable, Sendable {
        case still, trap(MobileDioramaTrap), exitGate(MobileDioramaExitGate), button(MobileDioramaButton), warp(MobileDioramaWarpGadget)
        case mechanism(MobileDioramaMechanism)
        case utility(MobileDioramaUtility)
    }

    public let kind: Kind
    public let bounds: MobileRect
    public let contact: MobileRect
    public let hatchOpening: Range<Int>?
    public let motion: Motion
    public var warp: MobileDioramaWarpGadget? {
        if case let .warp(gadget) = motion { return gadget }
        return nil
    }
    public var trap: MobileDioramaTrap? {
        if case let .trap(trap) = motion { return trap }
        return nil
    }
    public var button: MobileDioramaButton? {
        if case let .button(button) = motion { return button }
        return nil
    }
    public var gate: MobileDioramaExitGate? {
        if case let .exitGate(gate) = motion { return gate }
        return nil
    }
    public var mechanism: MobileDioramaMechanism? {
        if case let .mechanism(mechanism) = motion { return mechanism }
        return nil
    }
    public var utility: MobileDioramaUtility? {
        if case let .utility(gadget) = motion { return gadget }
        return nil
    }

    init(_ kind: Kind, x: Int, y: Int, width: Int, height: Int,
         contact: MobileRect? = nil, hatchOpening: Range<Int>? = nil, motion: Motion = .still) {
        self.kind = kind
        bounds = .init(x: Double(x), y: Double(y), width: Double(width), height: Double(height))
        self.contact = contact ?? bounds
        self.hatchOpening = hatchOpening
        self.motion = motion
    }

    public func hasSamePlacement(as other: Self) -> Bool {
        kind == other.kind && bounds == other.bounds && contact == other.contact && hatchOpening == other.hatchOpening
            && warp?.id == other.warp?.id && warp?.anchor == other.warp?.anchor
            && warp?.role == other.warp?.role && warp?.pair == other.warp?.pair
            && trap?.id == other.trap?.id && trap?.style == other.trap?.style
            && button?.id == other.button?.id && gate?.id == other.gate?.id && gate?.isLockable == other.gate?.isLockable
            && mechanism?.id == other.mechanism?.id && mechanism?.kind == other.mechanism?.kind
            && mechanism?.regions == other.mechanism?.regions && mechanism?.direction == other.mechanism?.direction
            && mechanism?.circuitID == other.mechanism?.circuitID && mechanism?.verticalSpeed == other.mechanism?.verticalSpeed
            && utility?.id == other.utility?.id && utility?.effect == other.utility?.effect && utility?.skill == other.utility?.skill
    }
}

/// Optional source-art classification; unspecified artwork is not presumed natural.
public enum MobileDioramaAuthoredSurface: Sendable { case unspecified, bedrock, masonry }

public struct MobileDioramaTerrain: Sendable {
    public let width: Int
    public let height: Int
    public let solid: [UInt8]
    public let initialSolid: [UInt8]
    public let steel: [UInt8]
    public let style: Int?
    public let artwork: [UInt8]
    /// Optional 2× display-only terrain texture, in the same coordinate space as artwork.
    public let highResolutionArtwork: [UInt8]
    public let authoredSurface: MobileDioramaAuthoredSurface
    public let spatialTerrainDetails: [UInt8]
    public let ice: [MobileRect]
    public let stonerOwners: [Int32]?

    init(width: Int, height: Int, solid: [UInt8], initialSolid: [UInt8],
         steel: [UInt8] = [], style: Int? = nil, artwork: [UInt8] = [],
         highResolutionArtwork: [UInt8] = [], authoredSurface: MobileDioramaAuthoredSurface = .unspecified,
         spatialTerrainDetails: [UInt8] = [], ice: [MobileRect] = [],
         stonerOwners: [Int32]? = nil) {
        self.width = width
        self.height = height
        self.solid = solid
        self.initialSolid = initialSolid
        self.steel = steel
        self.style = style
        self.artwork = artwork
        self.highResolutionArtwork = highResolutionArtwork
        self.authoredSurface = authoredSurface
        self.spatialTerrainDetails = spatialTerrainDetails
        self.ice = ice
        self.stonerOwners = stonerOwners
    }
}
