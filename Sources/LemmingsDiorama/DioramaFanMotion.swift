import simd

public enum DioramaFanMotion {
    public struct Rotor: Equatable, Sendable {
        public let angle: Float
        public let compression: Float
    }

    public struct Streak: Equatable, Sendable {
        public let tail: SIMD3<Float>
        public let tip: SIMD3<Float>
        public let thickness: Float
        public let contact: Bool
    }

    public static func rotor(poweredTicks: Double, pressure: Double, held: Bool, fraction: Float,
                             reducedMotion: Bool) -> Rotor {
        guard held else { return .init(angle: 0, compression: 0) }
        let compression = Float(0.11 + 0.18 * pressure)
        guard !reducedMotion else { return .init(angle: 0, compression: compression) }
        let clock = time(poweredTicks, pressure: pressure, fraction: fraction)
        let angle = (clock * 2.18).truncatingRemainder(dividingBy: 2 * .pi)
        return .init(angle: Float(angle), compression: compression)
    }

    public static func draft(from source: SIMD2<Float>, to receiver: SIMD2<Float>, force: SIMD2<Float>,
                             poweredTicks: Double, pressure: Double, fraction: Float, width: Float, height: Float,
                             depth: Float, reducedMotion: Bool) -> [Streak] {
        let strength = simd_length(force)
        guard pressure > 0, strength > 0 else { return [] }
        let amount = min(1, strength)
        let mark = contact(at: receiver, direction: force / strength, strength: amount,
                           width: width, height: height, depth: depth - 0.16)
        if reducedMotion { return mark.map { [$0] } ?? [] }
        let span = receiver - source
        let length = simd_length(span)
        guard length > 3 else { return mark.map { [$0] } ?? [] }
        let axis = span / length
        let inset = min(2.8, length / 3)
        let travel = length - inset
        let clock = time(poweredTicks, pressure: pressure, fraction: fraction)
        let slots = min(3, max(1, Int(ceil(travel / 23))))
        var streaks: [Streak] = []
        for slot in 0..<slots {
            let wave = clock / 12 + Double(slot) / Double(slots)
            let progress = Float(wave - wave.rounded(.down))
            let tip = inset + travel * progress
            let size = min(7.2, travel * (0.27 + 0.16 * amount))
            let tail = max(inset, tip - size)
            guard tip - tail > 0.22, let clipped = DioramaLaserMotion.clip(from: source + axis * tail,
                to: source + axis * tip, width: width, height: height) else { continue }
            let fade = sin(.pi * progress)
            func lift(_ point: SIMD2<Float>) -> SIMD3<Float> {
                let path = simd_dot(point - source, axis) / length
                let curl = (0.28 + 0.88 * amount) * sin(.pi * path) * sin(progress * 2 * .pi)
                return [point.x, point.y, depth - 0.62 * path + curl]
            }
            streaks.append(.init(tail: lift(clipped.start), tip: lift(clipped.end),
                                 thickness: (0.45 + 0.54 * amount) * fade, contact: false))
        }
        if let mark { streaks.append(mark) }
        return streaks
    }

    private static func contact(at point: SIMD2<Float>, direction: SIMD2<Float>, strength: Float,
                                width: Float, height: Float, depth: Float) -> Streak? {
        guard (0...width).contains(point.x), (-height...0).contains(point.y),
              let mark = DioramaLaserMotion.clip(from: point - direction * (1.2 + 1.85 * strength), to: point,
                                                width: width, height: height) else { return nil }
        return .init(tail: [mark.start.x, mark.start.y, depth], tip: [mark.end.x, mark.end.y, depth],
                     thickness: 0.50 + 0.22 * strength, contact: true)
    }

    private static func time(_ poweredTicks: Double, pressure: Double, fraction: Float) -> Double {
        poweredTicks + Double(min(1, max(0, fraction))) * pressure
    }
}
