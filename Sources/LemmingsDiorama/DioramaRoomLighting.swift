import simd

/// Reads the dominant light of a real room from a cube map and turns it into a key-light
/// direction for the tabletop diorama. The result only changes how the diorama looks.
public enum DioramaRoomLighting {
    public struct Light: Equatable, Sendable {
        /// Unit vector from the diorama toward the light, in the cube map's space.
        public let direction: SIMD3<Float>
        /// Light colour, scaled so that the brightest channel is 1.
        public let colour: SIMD3<Float>
        /// 0 for an evenly lit room, 1 for a single strong light.
        public let confidence: Float
    }

    static let luminance = SIMD3<Float>(0.2126, 0.7152, 0.0722)

    /// Direction through the centre of one texel. Faces use the Metal order +X, −X, +Y, −Y, +Z, −Z.
    public static func direction(face: Int, x: Int, y: Int, size: Int) -> SIMD3<Float> {
        let u = (Float(x) + 0.5) / Float(size) * 2 - 1
        let v = (Float(y) + 0.5) / Float(size) * 2 - 1
        switch face {
        case 0: return [1, -v, -u]
        case 1: return [-1, -v, u]
        case 2: return [u, 1, v]
        case 3: return [u, -1, -v]
        case 4: return [u, -v, 1]
        default: return [-u, -v, -1]
        }
    }

    /// Finds the brightest region of the upper hemisphere. Returns nil when the room has
    /// no clear light direction, so the authored key light stays in place.
    public static func dominantLight(faces: [[SIMD3<Float>]], size: Int) -> Light? {
        guard faces.count == 6, size > 0, faces.allSatisfy({ $0.count == size * size }) else { return nil }
        var samples: [(direction: SIMD3<Float>, colour: SIMD3<Float>, brightness: Float, area: Float)] = []
        samples.reserveCapacity(6 * size * size)
        var total: Float = 0, area: Float = 0
        for face in 0..<6 {
            for y in 0..<size {
                for x in 0..<size {
                    let ray = direction(face: face, x: x, y: y, size: size)
                    let length = simd_length(ray)
                    let unit = ray / length
                    guard unit.y > -0.1 else { continue }
                    let colour = simd_max(faces[face][y * size + x], .zero)
                    let brightness = simd_dot(colour, luminance)
                    guard brightness.isFinite else { continue }
                    let solidAngle = 1 / (length * length * length)
                    samples.append((unit, colour, brightness, solidAngle))
                    total += brightness * solidAngle
                    area += solidAngle
                }
            }
        }
        guard area > 0, total > 0 else { return nil }
        let mean = total / area
        var pull = SIMD3<Float>.zero, tint = SIMD3<Float>.zero, energy: Float = 0
        for sample in samples where sample.brightness > mean {
            let weight = (sample.brightness - mean) * sample.area
            pull += sample.direction * weight
            tint += sample.colour * sample.area
            energy += weight
        }
        guard energy > 0 else { return nil }
        let focus = simd_length(pull) / energy
        guard focus > 0.35 else { return nil }
        let peak = max(tint.x, tint.y, tint.z)
        guard peak > 0 else { return nil }
        let contrast = min(1, energy / total)
        return Light(direction: simd_normalize(pull), colour: tint / peak,
                     confidence: min(1, max(0, (focus - 0.35) / 0.5)) * contrast)
    }

    /// Blends the room direction into the authored one and keeps the light high enough
    /// for shadows to land on the table near the diorama.
    public static func keyDirection(room: SIMD3<Float>, authored: SIMD3<Float>, weight: Float,
                                    minimumElevation: Float) -> SIMD3<Float> {
        let blend = simd_normalize(simd_normalize(authored) * (1 - weight) + simd_normalize(room) * weight)
        let lowest = sin(minimumElevation)
        guard blend.y < lowest else { return blend }
        var horizontal = SIMD3<Float>(blend.x, 0, blend.z)
        if simd_length(horizontal) < 1e-4 { horizontal = [authored.x, 0, authored.z] }
        horizontal = simd_normalize(horizontal) * cos(minimumElevation)
        return [horizontal.x, lowest, horizontal.z]
    }
}
