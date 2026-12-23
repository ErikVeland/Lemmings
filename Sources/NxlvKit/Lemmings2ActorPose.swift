import Foundation

/// The frame and anchor for a Lemmings 2 actor before the renderer applies the frame's crop offsets.
public struct Lemmings2ActorPose: Equatable, Sendable {
    public let name: String
    public let phase: Int
    /// Native temporal phase, without packed left/right sprite-strip offsets.
    public let motionPhase: Int
    public let offsetX: Int
    public let offsetY: Int
    public let mirrored: Bool

    /// A hidden actor has no pose. A missing native frame still allows the renderer to draw a replacement skin.
    public static func select(_ lem: Lemmings2Runtime.Lemming, tribe: Int,
                              frameCount: (String) -> Int) -> Self? {
        guard (0..<12).contains(tribe), lem.age >= 0, lem.pose >= 0 else { return nil }
        let name: String
        let offsetX: Int, offsetY: Int, phase: Int
        var directional = true
        var mirrored = false
        // PROCESS 7726 state geometry plus each native frame's L2VL
        // anchor. Cropped frames must not move the feet between frames.
        switch lem.state {
        case .walking where frameCount("WALKER") == 16:
            name = "WALKER"; offsetX = -2; offsetY = -10
            phase = Lemmings2Walker.phase(x: lem.x, direction: lem.direction); directional = false
        case .exiting:
            name = String(format: "LM%02X", 0x50 + (tribe == 9 ? 8 : tribe))
            offsetX = -7; offsetY = -[13, 10, 12, 13, 13, 11, 15, 9, 11, 9, 13, 10][tribe]
            phase = lem.age; directional = false
        case .teleporting:
            name = "LM81"; offsetX = -8; offsetY = -12; phase = min(26, lem.pose); directional = false
        case .switchingValve:
            name = "LM82"; offsetX = -8; offsetY = -9; phase = lem.age; directional = false
        case .trapDying:
            name = String(format: "LM%02X", lem.deathSprite); offsetX = -8
            offsetY = -([126: 16, 127: 15, 128: 10][lem.deathSprite] ?? 10); phase = lem.age; directional = false
        case .cannonLoading, .cannonFlying:
            if lem.state == .cannonLoading && lem.pose == 44 { return nil }
            name = "LM5C"; offsetX = -9; offsetY = -10; phase = lem.pose; directional = false
        case .catapultLoading:
            name = "LM6E"; offsetX = -7; offsetY = -12; phase = lem.pose; directional = false
        case .chainRiding:
            name = "LM4F"; offsetX = -7; offsetY = -12; phase = lem.pose
        case .superFlying:
            name = "LM25"; offsetX = lem.superFlight?.horizontal == true ? -7 : -9
            offsetY = lem.superFlight?.horizontal == true ? -8 : -16; phase = lem.pose; directional = false
        case .arching:
            // LM05 has 16 preparation frames per direction. Both directions share the 39 aim and release frames.
            let preparing = lem.pose < 16
            name = "LM05"; offsetX = preparing ? (lem.direction > 0 ? -6 : -11) : -8
            offsetY = -16; phase = lem.pose + (preparing && lem.direction < 0 ? 16 : 0)
            directional = false
        case .skiing, .skiingAir:
            name = "LM1E"; offsetX = lem.direction > 0 ? -7 : -8; offsetY = -10; phase = lem.pose
        case .poleVaulting:
            name = "LM20"; offsetX = -7; offsetY = -11; phase = lem.pose
        case .poleShrugging:
            name = "LM6C"; offsetX = -7; offsetY = -9; phase = lem.age
        case .magnoBooting:
            name = "LM19"; offsetX = -7; offsetY = -16; phase = lem.pose
        case .throwing:
            name = "LM10"; offsetX = -7; offsetY = -10; phase = lem.pose
        case .spearing:
            name = "LM1B"; offsetX = -7; offsetY = -9; phase = lem.pose
        case .carpetFlying:
            name = "LM0E"; offsetX = -8; offsetY = -10; phase = lem.age < 16 ? lem.age : 16 + (lem.age - 16) % 12
        case .surfing:
            name = "LM26"; offsetX = -8; offsetY = -14; phase = lem.pose
        case .sliding:
            name = "LM29"; offsetX = lem.direction > 0 ? -6 : -9
            offsetY = [-13, -13, -13, -13, -13, -12, -9, -7, -7, -9, -9, -9][min(11, lem.pose)]; phase = lem.pose
        case .hanging:
            name = "LM84"; offsetX = lem.direction > 0 ? -8 : -7; offsetY = -9; phase = lem.age
        case .climbingTransfer:
            name = "LM85"; offsetX = lem.direction > 0 ? -7 : -8; offsetY = -11; phase = lem.age
        case .skating:
            name = "LM0A"; offsetX = -7; offsetY = -9; phase = lem.pose
        case .slipping:
            name = "LM6F"; offsetX = lem.direction > 0 ? -8 : -7; offsetY = -10; phase = lem.age % 8
        case .iceRecovering:
            name = "LM6D"; offsetX = -7; offsetY = -10; phase = lem.pose
        case .twisting:
            name = "LM2E"; offsetX = -8; offsetY = -11; phase = lem.age % 16; directional = false
        case .jetPacking:
            name = "LM2B"; offsetX = -7; offsetY = -10; phase = lem.pose; directional = false
        case .rolling, .rollingAir:
            name = "LM0D"; offsetX = -8; offsetY = -10; phase = lem.pose
        case .shimmyJump, .shimming:
            name = "LM2C"; offsetX = lem.direction > 0 ? -7 : -8; offsetY = -9
            let sequence = lem.runner ? [0, 0, 1, 1, 2, 2, 2, 3, 3, 3, 4] : [0, 1, 2, 2, 3, 3, 4]
            phase = lem.state == .shimming ? lem.age : sequence[min(sequence.count - 1, lem.age)]
        case .diving:
            name = "LM23"; offsetX = lem.direction > 0 ? -7 : -8; offsetY = -10
            let sequence = lem.runner ? [2, 3, 4, 4, 4, 4, 4, 4, 5, 6, 7, 8] : [0, 1, 2, 3, 4, 4, 4, 4, 4, 4, 5, 5, 6, 7, 8]
            phase = sequence[min(sequence.count - 1, lem.age)]
        case .drowning:
            name = "LM5D"; offsetX = -7; offsetY = -11; phase = lem.age; directional = false
        case .kayaking, .kayakPacking:
            name = "LM0B"; offsetX = -8; offsetY = -11
            phase = lem.state == .kayakPacking ? max(0, 23 - lem.age) : lem.age < 24 ? lem.age : 24 + (lem.age - 24) % 16
        case .flyingIcarus:
            name = "LM31"; offsetX = -8; offsetY = -13; phase = lem.age % 16
        case .hangGliding:
            name = "LM32"; offsetX = lem.direction > 0 ? -8 : -7; offsetY = -7; phase = 0
        case .roping:
            name = "LM2D"; offsetX = -8; offsetY = -10; directional = false
            phase = lem.pose == 0 ? (lem.age < 9 ? lem.age : min(28, lem.age + 9)) : lem.pose == 1 ? 33 : 44
        case .firingBazooka:
            name = "LM1A"; offsetX = -7; offsetY = -12; phase = lem.age
        case .firingMortar:
            name = "LM21"; offsetX = -7; offsetY = -9
            phase = lem.age < 13 ? lem.age : max(0, 22 - lem.age)
        case .rockClimbing:
            name = "LM2A"; offsetX = lem.direction > 0 ? -10 : -5; offsetY = -12
            phase = lem.pose * 16 + lem.age % 16
        case .hoisting:
            name = "LM7D"; offsetX = -8; offsetY = -9; phase = lem.age
        case .planting:
            name = "LM27"; offsetX = -8; offsetY = -10; phase = lem.age
        case .ballooning:
            name = "LM04"; offsetX = -7; offsetY = -10
            phase = lem.age < 17 ? lem.age : 9 + (lem.age - 9) % 8; directional = false
        case .filling, .sandPouring, .gluePouring:
            name = lem.state == .filling ? "LM03" : lem.state == .sandPouring ? "LM2F" : "LM30"
            offsetX = -8; offsetY = -15; phase = lem.age
        case .attracting:
            name = String(format: "LM%02X", 95 + tribe)
            offsetX = -7; offsetY = -[10, 12, 9, 10, 9, 13, 10, 10, 9, 9, 9, 12][tribe]
            phase = lem.age; directional = false
        case .dancing:
            name = String(format: "LM%02X", 66 + tribe)
            offsetX = -7; offsetY = -[10, 9, 9, 10, 9, 11, 9, 10, 10, 9, 9, 12][tribe]
            phase = lem.age; directional = false
        case .parachuting:
            name = "LM28"; offsetX = -8; offsetY = -12; phase = lem.age % 16; directional = false
        case .swimming:
            name = "LM0C"; offsetX = -8; offsetY = -6; phase = lem.age % 16
        case .leavingWater:
            name = "LM83"
            offsetX = lem.work == 1 ? (lem.direction > 0 ? -8 : -7) : (lem.direction > 0 ? -10 : -5)
            offsetY = (lem.age == 0 ? -3 : [-3, -3, -3, -4, -6, -8, -8, -8, -8, -8, -9, -9][min(11, lem.age - 1)]) - (lem.work == 1 ? 8 : 0)
            phase = min(12, lem.age)
        case .blastBombing:
            name = "LM07"; offsetX = -7; offsetY = -10; phase = lem.age; directional = false
        case .lasering:
            name = "LM17"; offsetX = -8; offsetY = -16; phase = lem.age % 2
        case .flaming:
            name = "LM24"; offsetX = -8; offsetY = -16; phase = lem.age % 2
        case .scooping:
            name = "LM08"; offsetX = lem.direction > 0 ? -6 : -9; offsetY = -12; phase = lem.age % 20
        case .fencing:
            name = "LM1C"; offsetX = lem.direction > 0 ? -3 : -12; offsetY = -11; phase = lem.age % 16
        case .clubBashing:
            name = "LM0F"; offsetX = -7; offsetY = -10; phase = lem.age % 32
        case .stomping:
            name = "LM1D"; offsetX = -7
            // PROCESS 65cf adjusts the sprite anchor without moving its feet.
            offsetY = -9 - [0, 0, 1, 3, 3, 3, 1, 0][lem.age % 8]
            phase = lem.age % 8; directional = false
        case .running:
            name = "LM02"; offsetX = -7; offsetY = -11; phase = lem.age % 8
        case .hopping, .hopPreparing:
            name = lem.state == .hopPreparing ? "LM09" : "LM86"
            offsetX = -8; offsetY = lem.state == .hopPreparing ? -11 : -12
            phase = lem.state == .hopPreparing ? lem.age : [1, 2, 3, 3, 3, 4][min(5, lem.age)]
        case .jumping:
            name = "LM01"; offsetX = -8; offsetY = -9
            let sequence = lem.runner ? [0, 0, 0, 0, 1, 2, 3, 3, 4] : [0, 0, 1, 2, 3, 4]
            phase = sequence[min(sequence.count - 1, lem.age)]
        case .tumbling:
            name = "LM41"; offsetX = -8; offsetY = -10; phase = lem.age % 8
        case .stunned:
            name = "LM42"; offsetX = -8; offsetY = -10; phase = lem.age
        case .digging:
            name = "LM11"; offsetX = -8; offsetY = -12; phase = lem.age % 16; directional = false
        case .climbing:
            name = "LM12"; offsetX = -8; offsetY = -13; phase = lem.age % 8
        case .building:
            name = "LM13"; offsetX = -8; offsetY = -13; phase = lem.age % 16
        case .stacking:
            name = "LM1F"; offsetX = lem.direction > 0 && (lem.work < 12 || lem.age >= 12) ? -9 : -8
            offsetY = lem.age % 16 >= 11 ? -9 : -11
            phase = lem.age % 32; directional = false
        case .platforming:
            name = "LM22"; offsetX = lem.direction > 0 ? -9 : -6; offsetY = -13; phase = lem.age
        case .platformerShrugging:
            name = "LM7C"; offsetX = lem.direction > 0 ? -9 : -7; offsetY = -13; phase = lem.age % 10
        case .bashing:
            name = "LM14"; offsetX = -7; offsetY = -10; phase = lem.age % 32
        case .mining:
            name = "LM15"; offsetX = -7; offsetY = -13; phase = lem.age % 24
        case .floating:
            name = "LM16"; offsetX = -7; offsetY = -16
            let frames = [1, 2, 3, 5, 5, 5, 5, 5, 5, 6, 7, 7, 6, 5, 4, 4]
            phase = frames[lem.age < 16 ? lem.age : 8 + (lem.age - 16) % 8]
        case .blocking:
            name = "LM33"; offsetX = -7; offsetY = -10; phase = lem.age % 16; directional = false
        case .falling:
            name = "LM40"; offsetX = -3; offsetY = -10; phase = lem.age % 4
        case .shrugging:
            name = "LM7B"; offsetX = lem.direction > 0 ? -9 : -8; offsetY = -13; phase = lem.age % 8
        case .exploding:
            guard lem.age < 16 else { return nil }
            name = "LM18"; offsetX = -7; offsetY = -10; phase = lem.age; directional = false
        case .saved, .dead, .trapped:
            return nil
        case .walking, .terrainRising:
            // External installations without extracted walker images use
            // the walking poses in the original cannon animation.
            name = "LM5C"; offsetX = -9; offsetY = -10; phase = 6 + lem.age % 8
            directional = false; mirrored = lem.direction < 0
        }
        let count = frameCount(name)
        let loops = lem.state == .attracting || lem.state == .dancing
        let framePhase = loops && count > 0 ? phase % count : phase
        let index = framePhase + (directional && lem.direction < 0 ? count / 2 : 0)
        return Self(name: name, phase: index, motionPhase: lem.state == .arching ? lem.pose : phase, offsetX: offsetX, offsetY: offsetY, mirrored: mirrored)
    }
}
