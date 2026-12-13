import Foundation

public struct DioramaSkillPose: Equatable, Sendable {
    public enum WorkImpact: Sendable { case terrain, steel }
    public enum ToolGesture: Sendable { case collect, drop, putDown, throwItem, push }
    public enum Tool: Sendable { case bazooka, mortar, laser, flame, filler, sand, glue }

    public var near: SIMD3<Float>
    public var far: SIMD3<Float>
    public var crouch: Float = 0
    public var lean: Float = 0
    public var twist: Float = 0
    public var toolPitch: Float = 0
    public var bowTension: Float = 0

    public static func thrower(frame: Int, running: Bool, spear: Bool, held: Bool,
                               reducedMotion: Bool) -> Self {
        let release = running ? (spear ? 26 : 25) : 13
        if held {
            let progress = ease(Float(frame - (running ? 20 : 0)) / Float(running ? 6 : 12))
            let gather = progress * (spear ? 0.88 : 1)
            return Self(near: [-0.17 - gather * 0.77, 1.17 + progress * 1.70, 1.23],
                        far: [0.89 + gather * 0.38, 1.53 + gather * 0.45, -1.09],
                        crouch: progress * (reducedMotion ? 0.16 : 0.34), lean: progress * 0.18,
                        twist: progress * 0.25, toolPitch: spear ? -0.08 + progress * 0.44 : 0)
        }
        let recovery = ease(Float(frame - release) / Float(running ? 11 : 7))
        let impulse = 1 - recovery
        return Self(near: [0.33 + impulse * 1.36, 1.02 + impulse * (spear ? 1.35 : 1.13), 1.13],
                    far: [0.21 - impulse * 0.68, 1.02 + impulse * 0.46, -1.14],
                    crouch: impulse * (reducedMotion ? 0.12 : 0.38), lean: impulse * -0.36,
                    twist: impulse * (reducedMotion ? 0.09 : -0.19))
    }

    public static func bow(draw: Float, elevation: Float, releaseFrame: Int?, reducedMotion: Bool) -> Self {
        let ready = ease(draw)
        let recoil = releaseFrame.map { 1 - ease(Float($0) / 5) } ?? 0
        let tension = releaseFrame == nil ? ready : 0
        let axis = SIMD3<Float>(cos(elevation), sin(elevation), 0)
        let near = SIMD3<Float>(0.48, 1.13 + ready * 0.65, 0.64) + axis * (0.46 + 0.71 * ready - 0.20 * recoil)
        let far = near - axis * (0.66 + 1.38 * tension + 0.80 * recoil) - [0, 0.08, 0.76]
        let bodyRecoil = reducedMotion ? 0 : recoil
        return Self(near: near, far: far, crouch: ready * 0.13 + bodyRecoil * 0.20,
                    lean: ready * 0.08 + bodyRecoil * 0.15, twist: -ready * 0.34,
                    toolPitch: elevation, bowTension: tension)
    }

    public static func rope(windUp: Float, castFrame: Int?, reducedMotion: Bool) -> Self {
        if let castFrame {
            let load = 1 - ease(Float(castFrame) / 5)
            return Self(near: [0.49 + 0.88 * load, 1.36 - 0.82 * load, 1.19],
                        far: [0.66, 1.05 + 0.29 * load, -1.15],
                        crouch: load * (reducedMotion ? 0.24 : 0.50), lean: -load * 0.36,
                        twist: -load * 0.14)
        }
        let wind = ease(windUp)
        return Self(near: [0.65 - 1.04 * wind, 0.82 + 1.95 * wind, 1.27],
                    far: [0.52 + 0.50 * wind, 1.06 + 0.55 * wind, -1.12],
                    crouch: wind * (reducedMotion ? 0.16 : 0.42), lean: wind * 0.13,
                    twist: wind * 0.29, toolPitch: -0.70 + wind * 1.48)
    }

    public static func terrainWork(direction: SIMD2<Float>, frame: Int, cycle: Int, placing: Bool,
                                   impact: WorkImpact?, reducedMotion: Bool) -> Self {
        let angle = atan2(direction.y, direction.x)
        let duration = max(2, cycle)
        let progress = frame <= 0 ? 1 : Float((frame - 1) % duration) / Float(duration - 1)
        let windUp = ease((progress - 0.30) / 0.70)
        let reach: Float = switch impact {
        case .terrain: 1.47
        case .steel: 0.86
        case nil: (placing ? 0.83 : 0.93) - windUp * 0.48
        }
        let direction = SIMD3<Float>(cos(angle), sin(angle), 0)
        let near: SIMD3<Float> = placing && impact == .terrain
            ? [0.45 + 0.55 * direction.x, 0.40, 1.08]
            : SIMD3<Float>(0.39, 1.78, 1.08) + direction * reach
        let far = near - [0, 0, 2.17] - direction * (placing ? 0 : 0.79)
        let compression: Float = impact == nil ? 0.12 + windUp * 0.11 : 0.43 - 0.14 * max(0, direction.y)
        let lean = (impact == .steel ? 0.20 : -0.23) * direction.x * (impact == nil ? 0.34 : 1)
        let pitch = impact == nil ? angle + windUp * (placing ? 0.24 : 0.60) : angle
        return Self(near: near, far: far, crouch: compression * (reducedMotion ? 0.46 : 1),
                    lean: lean, twist: reducedMotion ? 0 : 0.15 * windUp * direction.x, toolPitch: pitch)
    }

    public static func equipmentGesture(_ gesture: ToolGesture, age: Int, reducedMotion: Bool) -> Self {
        let impulse = 1 - ease(Float(age) / 4)
        let reach: SIMD3<Float> = switch gesture {
        case .collect, .drop: [0.58, -1.08, 0.07]
        case .putDown: [0.94, -1.11, 0.1]
        case .throwItem: [1.07, 1.22, 0.08]
        case .push: [1.30, 0.55, 0.02]
        }
        let both = gesture == .push || gesture == .putDown
        return Self(near: SIMD3<Float>(0.37, 1.25, 1.03) + reach * impulse,
                    far: SIMD3<Float>(0.29, 1.21, -1.03) + reach * impulse * (both ? 0.95 : 0.26),
                    crouch: (reach.y < 0 ? 0.46 : 0.17) * impulse * (reducedMotion ? 0.42 : 1),
                    lean: -0.20 * impulse, twist: reducedMotion ? 0 : 0.14 * impulse)
    }

    public static func tool(_ kind: Tool, frame: Int, streaming: Bool, shotAge: Int?, reducedMotion: Bool) -> Self {
        let time = Float(frame)
        let follow: Float = reducedMotion ? 0 : 1
        let kick = shotAge.map { 1 - ease(Float($0) / 6) } ?? 0
        let recoil = kick * (0.20 + 0.80 * follow)
        switch kind {
        case .bazooka:
            let raise = ease(time / 8) * (1 - ease((time - 15) / 11))
            return .init(near: [0.57 + 0.45 * raise - 0.32 * recoil, 1.50 + 0.77 * raise + 0.25 * recoil, 1.24],
                         far: [0.86 + 0.64 * raise - 0.46 * recoil, 1.23 + 0.68 * raise, -1.14],
                         crouch: 0.16 * raise + 0.47 * recoil, lean: 0.07 * raise + 0.42 * recoil,
                         twist: (0.28 * raise - 0.37 * recoil) * follow, toolPitch: 0.13 + 0.25 * raise + 0.29 * recoil)
        case .mortar:
            let lower = ease(time / 9) * (1 - ease((time - 16) / 6))
            return .init(near: [0.57 + 0.96 * lower - 0.35 * recoil, 1.11 - 0.73 * lower + 0.43 * recoil, 1.13],
                         far: [0.39 + 1.06 * lower - 0.25 * recoil, 1.17 - 0.56 * lower + 0.34 * recoil, -1.12],
                         crouch: 1.04 * lower + 0.41 * recoil, lean: -0.47 * lower + 0.37 * recoil,
                         twist: 0.19 * lower * follow, toolPitch: 0.61 + 0.38 * lower + 0.26 * recoil)
        case .laser:
            let brace: Float = streaming ? 1 : 0
            let hum = sin(time * 0.78) * brace * follow
            return .init(near: [0.74, 2.11 + 0.43 * brace + 0.09 * hum, 1.22],
                         far: [0.62, 1.23 + 0.50 * brace, -1.06],
                         crouch: 0.23 * brace, lean: 0.09 + 0.11 * brace, twist: 0.12 * hum,
                         toolPitch: 1.08 + 0.49 * brace)
        case .flame:
            let brace: Float = streaming ? 1 : 0
            let flutter = sin(time * 1.42) * follow * brace
            return .init(near: [0.92 + 0.44 * brace, 1.35 + 0.05 * flutter, 1.26],
                         far: [0.59 + 0.25 * brace, 1.43, -1.12],
                         crouch: 0.46 * brace, lean: -0.20 * brace + 0.08 * flutter,
                         twist: 0.16 * flutter, toolPitch: -0.10 + 0.10 * brace)
        case .filler, .sand, .glue:
            let raise = streaming ? 1 : ease(time / 4) * (1 - ease((time - 4) / 6))
            let pitch: Float = switch kind {
            case .filler: 0.91
            case .sand: 0.77
            default: 0.62
            }
            let weight: Float = kind == .sand ? 0.49 : 0.31
            return .init(near: [0.70 + 0.66 * raise, 1.24 + 1.58 * raise, 1.11],
                         far: [0.54 + 0.62 * raise, 1.15 + (kind == .glue ? 0.74 : 1.42) * raise, -1.13],
                         crouch: weight * raise, lean: -0.11 - 0.19 * raise,
                         twist: 0.23 * raise * follow, toolPitch: pitch + 0.30 * raise)
        }
    }

    public static func neoLaser(frame: Int, active: Bool, blocked: Bool, reducedMotion: Bool) -> Self {
        let ready = active ? 1 : 0.58 + 0.42 * ease(Float(frame) / 4)
        let press: Float = blocked ? 1 : 0
        let pulse = active && !reducedMotion ? sin(Float(frame) * 0.78) : 0
        return .init(near: [0.71, 1.59 + 0.69 * ready, 1.36],
                     far: [-0.24, 1.41 + 0.27 * ready + 0.08 * pulse, -1.30],
                     crouch: 0.24 * ready + 0.15 * press, lean: -0.13 + 0.14 * press,
                     twist: 0.06 * pulse, toolPitch: 0.32 + 0.47 * ready)
    }

    public func interpolated(to next: Self, fraction: Float) -> Self {
        if fraction <= 0 { return self }
        if fraction >= 1 { return next }
        let weight = Self.ease(fraction)
        return Self(near: near + (next.near - near) * weight, far: far + (next.far - far) * weight,
                    crouch: crouch + (next.crouch - crouch) * weight, lean: lean + (next.lean - lean) * weight,
                    twist: twist + (next.twist - twist) * weight,
                    toolPitch: toolPitch + (next.toolPitch - toolPitch) * weight,
                    bowTension: bowTension + (next.bowTension - bowTension) * weight)
    }

    private static func ease(_ value: Float) -> Float {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }
}
